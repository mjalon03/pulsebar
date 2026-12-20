import Foundation

public enum HTTPClient {
    public static func get(url: URL, headers: [String: String], timeout: TimeInterval = 20) throws -> (Int, Data) {
        try send(url: url, method: "GET", headers: headers, body: nil, timeout: timeout)
    }

    public static func post(url: URL, headers: [String: String], body: Data, timeout: TimeInterval = 20) throws -> (Int, Data) {
        try send(url: url, method: "POST", headers: headers, body: body, timeout: timeout)
    }

    private static func send(url: URL, method: String, headers: [String: String], body: Data?, timeout: TimeInterval) throws -> (Int, Data) {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let semaphore = DispatchSemaphore(value: 0)
        let box = ResponseBox()
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            box.data = data
            box.response = response
            box.error = error
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + timeout + 2) == .timedOut {
            task.cancel()
            throw APIError.message("Request timed out")
        }
        if let error = box.error { throw error }
        let status = (box.response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, box.data ?? Data())
    }
}

private final class ResponseBox: @unchecked Sendable {
    var data: Data?
    var response: URLResponse?
    var error: Error?
}

public enum APIError: Error, LocalizedError {
    case message(String)
    public var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

public enum OpenAIUsageClient {
    public static func read(adminKey: String, creditUSD: Double?, creditRecordedAt: Date?, now: Date = Date()) -> ProviderUsage {
        let key = adminKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return ProviderUsage(
                id: "openai",
                title: "OpenAI API",
                status: .missingSetup,
                headline: "Add an Admin API key",
                lines: [
                    "Usage and spend need an organization Admin key.",
                    "OpenAI has no remaining-credit API. Enter the balance from the Billing page to estimate what is left.",
                ]
            )
        }

        do {
            let calendar = Calendar.current
            let startOfToday = calendar.startOfDay(for: now)
            let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? startOfToday
            let todayTokens = try completionTokens(adminKey: key, start: startOfToday, end: now, bucket: "1h")
            let monthTokens = try completionTokens(adminKey: key, start: startOfMonth, end: now, endExclusivePadding: true, bucket: "1d")
            let monthCost = try costs(adminKey: key, start: startOfMonth, end: now)
            let todayCost = try costs(adminKey: key, start: startOfToday, end: now)

            var lines = [
                "Today: \(Formatters.tokens(todayTokens.tokens)) tokens · \(todayTokens.requests) requests · \(Formatters.money(todayCost, currency: "USD"))",
                "This month: \(Formatters.tokens(monthTokens.tokens)) tokens · \(monthTokens.requests) requests · \(Formatters.money(monthCost, currency: "USD"))",
            ]

            var headline = "\(Formatters.tokens(todayTokens.tokens)) tokens today"
            if let creditUSD, let creditRecordedAt {
                let spentSince = try costs(adminKey: key, start: creditRecordedAt, end: now)
                let left = creditUSD - spentSince
                headline = "\(Formatters.money(left, currency: "USD")) estimated left"
                lines.append("Estimate starts from \(Formatters.money(creditUSD, currency: "USD")) recorded \(Formatters.relativeAge(creditRecordedAt, now: now)), minus spend since then.")
                lines.append("A top-up or grant after that date is not included until you record the new balance.")
            } else {
                lines.append("Remaining credit is unknown. OpenAI does not expose the prepaid balance through the API.")
            }

            return ProviderUsage(
                id: "openai",
                title: "OpenAI API",
                status: .ready,
                headline: headline,
                lines: lines,
                updatedAt: now
            )
        } catch {
            return ProviderUsage(id: "openai", title: "OpenAI API", status: .error, headline: error.localizedDescription)
        }
    }

    private static func completionTokens(adminKey: String, start: Date, end: Date, endExclusivePadding: Bool = false, bucket: String) throws -> (tokens: Int64, requests: Int64) {
        var tokens: Int64 = 0
        var requests: Int64 = 0
        var page: String?
        var pages = 0
        let endTime = Int(end.timeIntervalSince1970) + (endExclusivePadding ? 1 : 1)
        repeat {
            var components = URLComponents(string: "https://api.openai.com/v1/organization/usage/completions")!
            var items = [
                URLQueryItem(name: "start_time", value: String(Int(start.timeIntervalSince1970))),
                URLQueryItem(name: "end_time", value: String(endTime)),
                URLQueryItem(name: "bucket_width", value: bucket),
                URLQueryItem(name: "limit", value: bucket == "1h" ? "24" : "31"),
            ]
            if let page { items.append(URLQueryItem(name: "page", value: page)) }
            components.queryItems = items
            let (status, data) = try HTTPClient.get(url: components.url!, headers: authHeaders(adminKey))
            try throwIfNeeded(status: status, data: data, label: "OpenAI usage")
            let object = try jsonObject(data)
            for bucketObject in object["data"] as? [[String: Any]] ?? [] {
                for result in bucketObject["results"] as? [[String: Any]] ?? [] {
                    let input = Int64(intValue(result["input_tokens"]) ?? 0)
                    let output = Int64(intValue(result["output_tokens"]) ?? 0)
                    tokens += input + output
                    requests += Int64(intValue(result["num_model_requests"]) ?? 0)
                }
            }
            let hasMore = (object["has_more"] as? Bool) ?? false
            page = hasMore ? object["next_page"] as? String : nil
            pages += 1
        } while page != nil && pages < 8
        return (tokens, requests)
    }

    static func costs(adminKey: String, start: Date, end: Date) throws -> Double {
        var total = 0.0
        var page: String?
        var pages = 0
        repeat {
            var components = URLComponents(string: "https://api.openai.com/v1/organization/costs")!
            var items = [
                URLQueryItem(name: "start_time", value: String(Int(start.timeIntervalSince1970))),
                URLQueryItem(name: "end_time", value: String(Int(end.timeIntervalSince1970) + 1)),
                URLQueryItem(name: "bucket_width", value: "1d"),
                URLQueryItem(name: "limit", value: "31"),
            ]
            if let page { items.append(URLQueryItem(name: "page", value: page)) }
            components.queryItems = items
            let (status, data) = try HTTPClient.get(url: components.url!, headers: authHeaders(adminKey))
            try throwIfNeeded(status: status, data: data, label: "OpenAI costs")
            let object = try jsonObject(data)
            for bucketObject in object["data"] as? [[String: Any]] ?? [] {
                for result in bucketObject["results"] as? [[String: Any]] ?? [] {
                    if let amount = result["amount"] as? [String: Any] {
                        total += doubleValue(amount["value"]) ?? 0
                    }
                }
            }
            let hasMore = (object["has_more"] as? Bool) ?? false
            page = hasMore ? object["next_page"] as? String : nil
            pages += 1
        } while page != nil && pages < 8
        return total
    }

    private static func authHeaders(_ key: String) -> [String: String] {
        [
            "Authorization": "Bearer \(key)",
            "Content-Type": "application/json",
        ]
    }
}

public enum DeepSeekUsageClient {
    public static func read(apiKey: String, history: BalanceHistory, now: Date = Date()) -> ProviderUsage {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return ProviderUsage(
                id: "deepseek",
                title: "DeepSeek API",
                status: .missingSetup,
                headline: "Add a DeepSeek API key",
                lines: ["Balance comes from the official /user/balance endpoint. Spend is the drop in that balance."]
            )
        }
        do {
            let url = URL(string: "https://api.deepseek.com/user/balance")!
            let (status, data) = try HTTPClient.get(url: url, headers: [
                "Authorization": "Bearer \(key)",
                "Accept": "application/json",
            ])
            try throwIfNeeded(status: status, data: data, label: "DeepSeek balance")
            let parsed = try parseBalance(data)
            history.record(provider: "deepseek", currency: parsed.currency, balance: parsed.total, at: now)
            let spentToday = history.spend(provider: "deepseek", since: Calendar.current.startOfDay(for: now))
            var lines = [
                "Available: \(parsed.available ? "yes" : "no")",
                "Granted: \(Formatters.money(parsed.granted, currency: parsed.currency))",
                "Topped up: \(Formatters.money(parsed.toppedUp, currency: parsed.currency))",
            ]
            if let spentToday {
                lines.append("Spent today: \(Formatters.money(spentToday, currency: parsed.currency))")
            } else {
                lines.append("Spend appears after PulseBar has seen the balance change.")
            }
            lines.append("DeepSeek reports balance, not a token ledger. Token counts are not published by this endpoint.")
            return ProviderUsage(
                id: "deepseek",
                title: "DeepSeek API",
                status: parsed.available ? .ready : .unavailable,
                headline: "\(Formatters.money(parsed.total, currency: parsed.currency)) left",
                lines: lines,
                updatedAt: now
            )
        } catch {
            return ProviderUsage(id: "deepseek", title: "DeepSeek API", status: .error, headline: error.localizedDescription)
        }
    }

    static func parseBalance(_ data: Data) throws -> (currency: String, total: Double, granted: Double, toppedUp: Double, available: Bool) {
        let object = try jsonObject(data)
        let available = (object["is_available"] as? Bool) ?? false
        let infos = object["balance_infos"] as? [[String: Any]] ?? []
        let preferred = infos.first { ($0["currency"] as? String)?.uppercased() == "USD" } ?? infos.first
        guard let preferred else {
            throw APIError.message("DeepSeek balance response had no currency row")
        }
        return (
            (preferred["currency"] as? String) ?? "USD",
            doubleValue(preferred["total_balance"]) ?? 0,
            doubleValue(preferred["granted_balance"]) ?? 0,
            doubleValue(preferred["topped_up_balance"]) ?? 0,
            available
        )
    }
}

public enum GrokAPIUsageClient {
    public static func read(managementKey: String, teamID: String, now: Date = Date()) -> ProviderUsage {
        let key = managementKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let team = teamID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !team.isEmpty else {
            return ProviderUsage(
                id: "grok-api",
                title: "Grok API",
                status: .missingSetup,
                headline: "Add a management key and team ID",
                lines: ["Prepaid balance and API usage come from the xAI Management API."]
            )
        }
        guard team.rangeOfCharacter(from: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted) == nil else {
            return ProviderUsage(id: "grok-api", title: "Grok API", status: .error, headline: "Team ID contains unexpected characters")
        }

        do {
            let balanceURL = URL(string: "https://management-api.x.ai/v1/billing/teams/\(team)/prepaid/balance")!
            let (balanceStatus, balanceData) = try HTTPClient.get(url: balanceURL, headers: [
                "Authorization": "Bearer \(key)",
                "Accept": "application/json",
            ])
            try throwIfNeeded(status: balanceStatus, data: balanceData, label: "Grok balance")
            let balance = try parsePrepaidBalance(balanceData)

            let startOfToday = Calendar.current.startOfDay(for: now)
            let startOfMonth = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: now)) ?? startOfToday
            let today = try usage(managementKey: key, teamID: team, start: startOfToday, end: now)
            let month = try usage(managementKey: key, teamID: team, start: startOfMonth, end: now)

            return ProviderUsage(
                id: "grok-api",
                title: "Grok API",
                status: .ready,
                headline: "\(Formatters.money(balance, currency: "USD")) prepaid left",
                lines: [
                    "Today: \(Formatters.tokens(today.tokens)) tokens · \(Formatters.money(today.usd, currency: "USD"))",
                    "This month: \(Formatters.tokens(month.tokens)) tokens · \(Formatters.money(month.usd, currency: "USD"))",
                ],
                updatedAt: now
            )
        } catch {
            return ProviderUsage(id: "grok-api", title: "Grok API", status: .error, headline: error.localizedDescription)
        }
    }

    static func parsePrepaidBalance(_ data: Data) throws -> Double {
        let object = try jsonObject(data)
        let total = object["total"] as? [String: Any]
        let cents = doubleValue(total?["val"]) ?? doubleValue(object["total"]) ?? 0
        // xAI reports prepaid credit changes with purchase amounts as negative cents.
        // The available balance uses the same signed cent value, so the spendable amount is the magnitude.
        return abs(cents) / 100
    }

    private static func usage(managementKey: String, teamID: String, start: Date, end: Date) throws -> (tokens: Int64, usd: Double) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        func query(value: String) throws -> Double {
            let body: [String: Any] = [
                "analyticsRequest": [
                    "timeRange": [
                        "startTime": formatter.string(from: start),
                        "endTime": formatter.string(from: end.addingTimeInterval(60)),
                        "timezone": "Etc/GMT",
                    ],
                    "timeUnit": "TIME_UNIT_DAY",
                    "values": [["name": value, "aggregation": "AGGREGATION_SUM"]],
                    "groupBy": value == "units" ? ["unit_type"] : [],
                    "filters": [],
                ],
            ]
            let data = try JSONSerialization.data(withJSONObject: body)
            let url = URL(string: "https://management-api.x.ai/v1/billing/teams/\(teamID)/usage")!
            let (status, response) = try HTTPClient.post(url: url, headers: [
                "Authorization": "Bearer \(managementKey)",
                "Content-Type": "application/json",
            ], body: data)
            try throwIfNeeded(status: status, data: response, label: "Grok usage")
            return try sumSeries(response)
        }

        let tokens = try query(value: "units")
        let usd = try query(value: "usd")
        return (Int64(tokens.rounded()), usd)
    }

    static func sumSeries(_ data: Data) throws -> Double {
        let object = try jsonObject(data)
        var total = 0.0
        for series in object["timeSeries"] as? [[String: Any]] ?? [] {
            for point in series["dataPoints"] as? [[String: Any]] ?? [] {
                if let values = point["values"] as? [Any] {
                    total += values.compactMap(doubleValue).reduce(0, +)
                }
            }
        }
        return total
    }
}

func jsonObject(_ data: Data) throws -> [String: Any] {
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw APIError.message("Response was not a JSON object")
    }
    return object
}

func throwIfNeeded(status: Int, data: Data, label: String) throws {
    guard (200..<300).contains(status) else {
        let text = String(decoding: data, as: UTF8.self)
        let snippet = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = snippet.count > 180 ? String(snippet.prefix(180)) : snippet
        if clipped.isEmpty {
            throw APIError.message("\(label) failed with HTTP \(status)")
        }
        throw APIError.message("\(label) failed with HTTP \(status): \(clipped)")
    }
}
