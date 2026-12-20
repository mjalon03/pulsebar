import Foundation

public enum AntigravityUsageReader {
    public static func read(now: Date = Date()) -> ProviderUsage {
        guard let executable = CommandRunner.findExecutable("agy") else {
            return ProviderUsage(
                id: "antigravity",
                title: "Antigravity",
                status: .missingSetup,
                headline: "Antigravity CLI not found",
                lines: ["Install agy, then agy login."]
            )
        }
        if let status = try? CommandRunner.run(executable: executable, arguments: ["login", "--status"], timeout: 8),
           status.status != 0 {
            return ProviderUsage(
                id: "antigravity",
                title: "Antigravity",
                status: .missingSetup,
                headline: "Antigravity is not signed in",
                lines: ["Run agy login, then refresh."]
            )
        }
        do {
            let result = try CommandRunner.run(
                executable: executable,
                arguments: ["usage", "--json"],
                timeout: 20
            )
            let combined = result.stdout + "\n" + result.stderr
            if let setup = antigravitySetupMessage(combined) {
                return setup
            }
            if result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return ProviderUsage(
                    id: "antigravity",
                    title: "Antigravity",
                    status: .error,
                    headline: message.isEmpty ? "agy usage returned no output" : message
                )
            }
            return parse(jsonText: result.stdout, now: now)
        } catch {
            return ProviderUsage(
                id: "antigravity",
                title: "Antigravity",
                status: .error,
                headline: error.localizedDescription
            )
        }
    }

    public static func parse(jsonText: String, now: Date = Date()) -> ProviderUsage {
        guard let data = jsonText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return ProviderUsage(id: "antigravity", title: "Antigravity", status: .error, headline: "Could not parse agy usage JSON")
        }

        let groups = quotaGroups(in: object)
        guard !groups.isEmpty else {
            let combined = [object["error"] as? String, object["response"] as? String].compactMap { $0 }.joined(separator: " ")
            if let setup = antigravitySetupMessage(combined) {
                return setup
            }
            let status = (object["status"] as? String) ?? ""
            let response = (object["response"] as? String) ?? (object["error"] as? String) ?? "agy usage did not include quota groups"
            return ProviderUsage(
                id: "antigravity",
                title: "Antigravity",
                status: status.uppercased() == "SUCCESS" ? .unavailable : .error,
                headline: response.split(whereSeparator: \.isNewline).first.map(String.init) ?? response
            )
        }

        var windows: [QuotaWindow] = []
        for group in groups {
            let groupName = (group["name"] as? String) ?? "Models"
            let buckets = group["buckets"] as? [[String: Any]] ?? []
            for bucket in buckets {
                let id = (bucket["id"] as? String) ?? "\(groupName)-\(windows.count)"
                let bucketName = (bucket["name"] as? String) ?? (bucket["label"] as? String) ?? "Limit"
                let disabled = (bucket["disabled"] as? Bool) ?? false
                let fraction = doubleValue(bucket["remaining_fraction"]) ?? doubleValue(bucket["remainingFraction"])
                let resetText = (bucket["reset_time"] as? String) ?? (bucket["resetAt"] as? String)
                let reset = resetText.flatMap { parseTimestamp($0) ?? ISO8601DateFormatter().date(from: $0) }
                windows.append(
                    QuotaWindow(
                        id: id,
                        label: "\(groupName) · \(shortBucketName(bucketName))",
                        remainingPercent: disabled ? nil : fraction.map { $0 * 100 },
                        resetsAt: disabled ? nil : reset,
                        disabled: disabled,
                        detail: disabled ? "Does not currently apply" : reset.map { Formatters.relativeReset($0, now: now) }
                    )
                )
            }
        }

        let remaining = windows.compactMap(\.remainingPercent)
        let headline: String
        if let lowest = remaining.min() {
            headline = "\(Formatters.percent(lowest)) left on the tightest quota"
        } else {
            headline = "Quota groups loaded"
        }
        return ProviderUsage(
            id: "antigravity",
            title: "Antigravity",
            status: .ready,
            headline: headline,
            windows: windows,
            updatedAt: now
        )
    }

    private static func quotaGroups(in object: [String: Any]) -> [[String: Any]] {
        if let command = object["command"] as? [String: Any],
           let data = command["data"] as? [String: Any],
           let groups = data["groups"] as? [[String: Any]] {
            return groups
        }
        if let groups = object["groups"] as? [[String: Any]] {
            return groups
        }
        return []
    }

    static func antigravitySetupMessage(_ text: String) -> ProviderUsage? {
        let lower = text.lowercased()
        if lower.contains("gemini api key") || lower.contains("aistudio.google.com") {
            return ProviderUsage(
                id: "antigravity",
                title: "Antigravity",
                status: .missingSetup,
                headline: "Antigravity is using a Gemini API key",
                lines: ["Run agy login with Google."]
            )
        }
        if lower.contains("sign in") || lower.contains("authentication failed") {
            return ProviderUsage(
                id: "antigravity",
                title: "Antigravity",
                status: .missingSetup,
                headline: "Antigravity is not signed in",
                lines: ["Run agy login, then refresh."]
            )
        }
        return nil
    }

    private static func shortBucketName(_ name: String) -> String {
        name.replacingOccurrences(of: " Limit Remaining", with: "")
            .replacingOccurrences(of: " Limit", with: "")
    }
}

public enum GrokCLIUsageReader {
    public static func read(now: Date = Date()) -> ProviderUsage? {
        guard let executable = CommandRunner.findExecutable("grok") else { return nil }
        do {
            let result = try CommandRunner.run(
                executable: executable,
                arguments: ["usage", "--json"],
                timeout: 20
            )
            let combined = result.stdout + "\n" + result.stderr
            if isSignedOut(combined) {
                return ProviderUsage(
                    id: "grok-plan",
                    title: "Grok plan",
                    status: .missingSetup,
                    headline: "Grok is not signed in",
                    lines: ["Run grok login, then refresh."]
                )
            }
            let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return ProviderUsage(
                    id: "grok-plan",
                    title: "Grok plan",
                    status: .error,
                    headline: message.isEmpty ? "grok usage returned no output" : message
                )
            }
            return parse(jsonText: text, now: now)
        } catch {
            return ProviderUsage(
                id: "grok-plan",
                title: "Grok plan",
                status: .error,
                headline: error.localizedDescription
            )
        }
    }

    static func isSignedOut(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("not signed in") || lower.contains("not logged in")
    }

    public static func parse(jsonText: String, now: Date = Date()) -> ProviderUsage {
        guard let data = jsonText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return ProviderUsage(id: "grok-plan", title: "Grok plan", status: .error, headline: "Could not parse grok usage JSON")
        }

        let status = (object["status"] as? String)?.lowercased() ?? ""
        if !status.isEmpty && status != "ok" && status != "success" {
            let message = (object["error"] as? String) ?? (object["message"] as? String) ?? "grok usage failed"
            return ProviderUsage(id: "grok-plan", title: "Grok plan", status: .error, headline: message)
        }

        guard let used = doubleValue(object["usedPercent"]) ?? doubleValue(object["used_percent"]) else {
            return ProviderUsage(
                id: "grok-plan",
                title: "Grok plan",
                status: .unavailable,
                headline: "grok usage did not report a used percentage"
            )
        }

        let remaining = max(0, 100 - used)
        let plan = (object["plan"] as? String) ?? "Grok"
        let period = ((object["period"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "plan"
        let resetText = (object["resetsAt"] as? String) ?? (object["resets_at"] as? String)
        let reset = resetText.flatMap { parseTimestamp($0) ?? ISO8601DateFormatter().date(from: $0) }
        var lines = ["Plan: \(plan)", "Window: \(period)"]
        if let pay = object["payAsYouGo"] as? [String: Any] {
            if let mode = pay["mode"] as? String {
                lines.append("Pay as you go: \(mode)")
            }
            if let cents = doubleValue(pay["usedCents"]) {
                lines.append("Pay-as-you-go used: \(Formatters.money(cents / 100, currency: "USD"))")
            }
        }

        return ProviderUsage(
            id: "grok-plan",
            title: "Grok plan",
            status: .ready,
            headline: "\(Formatters.percent(remaining)) left this \(period)",
            lines: lines,
            windows: [
                QuotaWindow(
                    id: "grok-plan",
                    label: "\(period.capitalized) limit",
                    remainingPercent: remaining,
                    resetsAt: reset,
                    detail: reset.map { Formatters.relativeReset($0, now: now) }
                ),
            ],
            updatedAt: now
        )
    }
}
