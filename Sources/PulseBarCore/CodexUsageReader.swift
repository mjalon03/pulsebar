import Foundation

public enum CodexUsageReader {
    public static func codexHome() -> URL {
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom)
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex")
    }

    public static func read(home: URL = codexHome(), now: Date = Date()) -> ProviderUsage {
        let sessions = home.appendingPathComponent("sessions")
        guard FileManager.default.fileExists(atPath: sessions.path) else {
            return ProviderUsage(
                id: "chatgpt",
                title: "ChatGPT",
                status: .missingSetup,
                headline: "No Codex sessions on this Mac",
                lines: [
                    "ChatGPT plan usage is shared with Codex.",
                    "OpenAI does not publish a ChatGPT usage API.",
                    "After Codex runs here, the latest 5-hour and weekly limits appear.",
                ]
            )
        }

        guard let snapshot = latestAccountLimits(in: sessions) else {
            return ProviderUsage(
                id: "chatgpt",
                title: "ChatGPT",
                status: .unavailable,
                headline: "Codex sessions have no rate-limit snapshot yet",
                lines: ["Run a Codex session once, then refresh."]
            )
        }

        var windows: [QuotaWindow] = []
        if let primary = snapshot.primary {
            windows.append(window(from: primary, id: "primary", now: now))
        }
        if let secondary = snapshot.secondary {
            windows.append(window(from: secondary, id: "secondary", now: now))
        }

        let tightest = windows.compactMap(\.remainingPercent).min()
        let headline: String
        if let tightest {
            headline = "\(Formatters.percent(tightest)) left on the tighter limit"
        } else {
            headline = "Limits recorded"
        }

        var lines = [
            "From the last Codex session on this Mac, \(Formatters.relativeAge(snapshot.capturedAt, now: now)).",
            "ChatGPT web use is included in the same allowance only after Codex has seen the updated limits.",
        ]
        if let plan = snapshot.plan, !plan.isEmpty {
            lines.insert("Plan: \(plan)", at: 0)
        }
        if snapshot.limitReached {
            lines.append("A usage limit was reached at that snapshot.")
        }

        return ProviderUsage(
            id: "chatgpt",
            title: "ChatGPT",
            status: .ready,
            headline: headline,
            lines: lines,
            windows: windows,
            updatedAt: snapshot.capturedAt
        )
    }

    static func latestAccountLimits(in sessions: URL) -> CodexLimitSnapshot? {
        let files = recentRollouts(in: sessions)
        var best: CodexLimitSnapshot?
        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                guard let snapshot = parseLine(String(line)) else { continue }
                if best == nil || snapshot.capturedAt > best!.capturedAt {
                    best = snapshot
                }
            }
        }
        return best
    }

    static func parseLine(_ line: String) -> CodexLimitSnapshot? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "event_msg",
              let payload = object["payload"] as? [String: Any],
              payload["type"] as? String == "token_count",
              let limits = payload["rate_limits"] as? [String: Any]
        else { return nil }

        let limitName = limits["limit_name"] as? String
        if let limitName, !limitName.isEmpty { return nil }
        if let limitID = limits["limit_id"] as? String, !limitID.isEmpty, limitID != "codex" {
            return nil
        }

        let primary = parseWindow(limits["primary"])
        let secondary = parseWindow(limits["secondary"])
        guard primary != nil || secondary != nil else { return nil }

        let timestamp = parseTimestamp(object["timestamp"]) ?? Date.distantPast
        let reached = limits["rate_limit_reached_type"] != nil && !(limits["rate_limit_reached_type"] is NSNull)
        return CodexLimitSnapshot(
            capturedAt: timestamp,
            plan: limits["plan_type"] as? String,
            primary: primary,
            secondary: secondary,
            limitReached: reached
        )
    }

    private static func parseWindow(_ value: Any?) -> CodexWindow? {
        guard let object = value as? [String: Any] else { return nil }
        let minutes = intValue(object["window_minutes"]) ?? 0
        guard minutes > 0 else { return nil }
        guard let used = doubleValue(object["used_percent"]) else { return nil }
        let reset = intValue(object["resets_at"]).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return CodexWindow(usedPercent: used, windowMinutes: minutes, resetsAt: reset)
    }

    private static func window(from window: CodexWindow, id: String, now: Date) -> QuotaWindow {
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

    private static func recentRollouts(in sessions: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: sessions,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var files: [(URL, Date)] = []
        for case let url as URL in enumerator {
            guard url.lastPathComponent.hasPrefix("rollout-"), url.pathExtension == "jsonl" else { continue }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            files.append((url, values?.contentModificationDate ?? .distantPast))
        }
        return files.sorted { $0.1 > $1.1 }.prefix(30).map(\.0)
    }
}

struct CodexLimitSnapshot {
    var capturedAt: Date
    var plan: String?
    var primary: CodexWindow?
    var secondary: CodexWindow?
    var limitReached: Bool
}

struct CodexWindow {
    var usedPercent: Double
    var windowMinutes: Int
    var resetsAt: Date?
}

func intValue(_ value: Any?) -> Int? {
    if let number = value as? Int { return number }
    if let number = value as? Double { return Int(number) }
    if let number = value as? NSNumber { return number.intValue }
    if let text = value as? String { return Int(text) }
    return nil
}

func doubleValue(_ value: Any?) -> Double? {
    if let number = value as? Double { return number }
    if let number = value as? Int { return Double(number) }
    if let number = value as? NSNumber { return number.doubleValue }
    if let text = value as? String { return Double(text) }
    return nil
}

func parseTimestamp(_ value: Any?) -> Date? {
    guard let text = value as? String else { return nil }
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = withFraction.date(from: text) { return date }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: text)
}

extension Formatters {
    public static func relativeAge(_ date: Date, now: Date = Date()) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        if seconds < 3_600 { return "\(seconds / 60)m ago" }
        if seconds < 86_400 { return "\(seconds / 3_600)h ago" }
        return "\(seconds / 86_400)d ago"
    }
}
