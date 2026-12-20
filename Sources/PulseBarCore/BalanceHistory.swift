import Foundation

public final class BalanceHistory: @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()

    public init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("PulseBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.url = base.appendingPathComponent("balance-history.json")
    }

    public func record(provider: String, currency: String, balance: Double, at date: Date) {
        lock.lock()
        defer { lock.unlock() }
        var file = loadUnlocked()
        var samples = file[provider] ?? []
        if let last = samples.last, abs(last.balance - balance) < 0.000_000_1, last.currency == currency {
            return
        }
        samples.append(BalanceSample(at: date, currency: currency, balance: balance))
        if samples.count > 400 {
            samples.removeFirst(samples.count - 400)
        }
        file[provider] = samples
        saveUnlocked(file)
    }

    /// Spend is the sum of balance drops. Increases are treated as top-ups and ignored.
    public func spend(provider: String, since: Date) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        let samples = (loadUnlocked()[provider] ?? []).filter { $0.at >= since.addingTimeInterval(-86_400) }
        guard samples.count >= 2 else { return nil }
        var spent = 0.0
        var sawDropWindow = false
        for index in 1..<samples.count {
            let previous = samples[index - 1]
            let current = samples[index]
            guard current.at >= since || previous.at >= since else { continue }
            sawDropWindow = true
            let delta = previous.balance - current.balance
            if delta > 0 { spent += delta }
        }
        return sawDropWindow ? spent : nil
    }

    private func loadUnlocked() -> [String: [BalanceSample]] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: [BalanceSample]].self, from: data)
        else { return [:] }
        return decoded
    }

    private func saveUnlocked(_ file: [String: [BalanceSample]]) {
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

private struct BalanceSample: Codable {
    var at: Date
    var currency: String
    var balance: Double
}
