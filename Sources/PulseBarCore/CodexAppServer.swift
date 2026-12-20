import Foundation

enum CodexAppServer {
    static func readLive(now: Date = Date()) -> ProviderUsage? {
        guard let executable = CommandRunner.findExecutable("codex") else { return nil }

        if let status = try? CommandRunner.run(executable: executable, arguments: ["login", "status"], timeout: 8) {
            let text = (status.stdout + "\n" + status.stderr).lowercased()
            if status.status != 0 || text.contains("not logged in") || text.contains("not signed in") {
                return ProviderUsage(
                    id: "chatgpt",
                    title: "ChatGPT",
                    status: .missingSetup,
                    headline: "Codex is not signed in",
                    lines: ["Run codex login with ChatGPT."]
                )
            }
            if text.contains("api key") && !text.contains("chatgpt") {
                return ProviderUsage(
                    id: "chatgpt",
                    title: "ChatGPT",
                    status: .missingSetup,
                    headline: "Codex is using an API key",
                    lines: ["Run codex login and choose ChatGPT."]
                )
            }
        }

        do {
            let result = try readRateLimits(executable: executable, timeout: 20)
            return parse(result: result, now: now)
        } catch {
            return nil
        }
    }

    static func parse(result: [String: Any], now: Date = Date()) -> ProviderUsage? {
        let snapshot = accountSnapshot(in: result)
        guard let snapshot else { return nil }

        var windows: [QuotaWindow] = []
        if let primary = parseWindow(snapshot["primary"]) {
            windows.append(quotaWindow(from: primary, id: "primary", now: now))
        }
        if let secondary = parseWindow(snapshot["secondary"]) {
            windows.append(quotaWindow(from: secondary, id: "secondary", now: now))
        }
        guard !windows.isEmpty else { return nil }

        let tightest = windows.compactMap(\.remainingPercent).min()
        let headline = tightest.map { "\(Formatters.percent($0)) left on the tighter limit" } ?? "Limits loaded"
        var lines = ["Live ChatGPT limits from the signed-in Codex account."]
        if let plan = snapshot["planType"] as? String, !plan.isEmpty {
            lines.insert("Plan: \(plan)", at: 0)
        }
        if let credits = result["rateLimitResetCredits"] as? [String: Any],
           let count = intValue(credits["availableCount"]), count > 0 {
            lines.append("Rate-limit resets available: \(count)")
        }
        let reached = snapshot["rateLimitReachedType"] != nil && !(snapshot["rateLimitReachedType"] is NSNull)
        if reached {
            lines.append("A usage limit is currently reached.")
        }

        return ProviderUsage(
            id: "chatgpt",
            title: "ChatGPT",
            status: .ready,
            headline: headline,
            lines: lines,
            windows: windows,
            updatedAt: now
        )
    }

    private static func accountSnapshot(in result: [String: Any]) -> [String: Any]? {
        if let byID = result["rateLimitsByLimitId"] as? [String: Any] {
            if let codex = byID["codex"] as? [String: Any], isAccountBucket(codex) {
                return codex
            }
            for value in byID.values {
                if let bucket = value as? [String: Any], isAccountBucket(bucket) {
                    return bucket
                }
            }
        }
        if let limits = result["rateLimits"] as? [String: Any], isAccountBucket(limits) {
            return limits
        }
        return result["rateLimits"] as? [String: Any]
    }

    private static func isAccountBucket(_ bucket: [String: Any]) -> Bool {
        let limitName = bucket["limitName"] as? String
        if let limitName, !limitName.isEmpty { return false }
        if let limitID = bucket["limitId"] as? String, !limitID.isEmpty, limitID != "codex" {
            return false
        }
        return true
    }

    private static func parseWindow(_ value: Any?) -> CodexWindow? {
        guard let object = value as? [String: Any] else { return nil }
        let minutes = intValue(object["windowDurationMins"]) ?? intValue(object["window_minutes"]) ?? 0
        guard minutes > 0, let used = doubleValue(object["usedPercent"]) ?? doubleValue(object["used_percent"]) else {
            return nil
        }
        let resetSeconds = intValue(object["resetsAt"]) ?? intValue(object["resets_at"])
        let reset = resetSeconds.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return CodexWindow(usedPercent: used, windowMinutes: minutes, resetsAt: reset)
    }

    private static func quotaWindow(from window: CodexWindow, id: String, now: Date) -> QuotaWindow {
        let label: String
        if window.windowMinutes == 300 {
            label = "5-hour limit"
        } else if window.windowMinutes == 10_080 {
            label = "Weekly limit"
        } else if window.windowMinutes % 60 == 0 {
            label = "\(window.windowMinutes / 60)-hour limit"
        } else {
            label = "\(window.windowMinutes)-minute limit"
        }

        var remaining = max(0, 100 - window.usedPercent)
        var resets = window.resetsAt
        if let resetsAt = window.resetsAt, resetsAt <= now {
            remaining = 100
            resets = nil
        }
        return QuotaWindow(
            id: id,
            label: label,
            remainingPercent: remaining,
            resetsAt: resets,
            detail: resets.map { Formatters.relativeReset($0, now: now) }
        )
    }

    private static func readRateLimits(executable: String, timeout: TimeInterval) throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.environment = CommandRunner.enrichedEnvironment()

        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()

        defer {
            try? stdin.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }

        let reader = JSONLineReader(handle: stdout.fileHandleForReading)
        let deadline = Date().addingTimeInterval(timeout)

        try write(["method": "initialize", "id": 0, "params": [
            "clientInfo": ["name": "pulsebar", "title": "PulseBar", "version": "0.1.0"],
        ]], to: stdin.fileHandleForWriting)
        _ = try reader.waitForResponse(id: 0, deadline: deadline)

        try write(["method": "initialized"], to: stdin.fileHandleForWriting)
        try write([
            "method": "account/rateLimits/read",
            "id": 1,
            "params": ["excludeResetCreditDetails": true],
        ], to: stdin.fileHandleForWriting)

        let response = try reader.waitForResponse(id: 1, deadline: deadline)
        if let error = response["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "Codex could not read rate limits"
            throw CodexAppServerError.remote(message)
        }
        guard let result = response["result"] as? [String: Any] else {
            throw CodexAppServerError.remote("Codex returned no rate-limit result")
        }
        return result
    }

    private static func write(_ object: [String: Any], to handle: FileHandle) throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        handle.write(data)
        handle.write(Data([0x0A]))
    }
}

private enum CodexAppServerError: Error {
    case remote(String)
    case timedOut
}

private final class JSONLineReader: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    private var buffer = Data()
    private var finished = false

    init(handle: FileHandle) {
        self.handle = handle
        let thread = Thread { [weak self] in
            self?.readLoop()
        }
        thread.start()
    }

    func waitForResponse(id: Int, deadline: Date) throws -> [String: Any] {
        while Date() < deadline {
            if let line = popLine() {
                guard let data = line.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { continue }
                if intValue(object["id"]) == id {
                    return object
                }
                continue
            }
            if isFinishedAndEmpty() {
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        throw CodexAppServerError.timedOut
    }

    private func readLoop() {
        while true {
            let chunk = handle.availableData
            lock.lock()
            if chunk.isEmpty {
                finished = true
                lock.unlock()
                return
            }
            buffer.append(chunk)
            lock.unlock()
        }
    }

    private func popLine() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let range = buffer.firstRange(of: Data([0x0A])) else { return nil }
        let lineData = buffer.subdata(in: buffer.startIndex ..< range.lowerBound)
        buffer.removeSubrange(buffer.startIndex ..< range.upperBound)
        return String(decoding: lineData, as: UTF8.self)
    }

    private func isFinishedAndEmpty() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished && buffer.firstRange(of: Data([0x0A])) == nil
    }
}
