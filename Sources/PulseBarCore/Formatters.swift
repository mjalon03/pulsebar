import Foundation

public enum Formatters {
    public static func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value)
    }

    public static func bytes(_ value: UInt64) -> String {
        byteCount(Double(value))
    }

    public static func bytes(_ value: Double) -> String {
        byteCount(value)
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        "\(byteCount(bytesPerSecond))/s"
    }

    public static func compactRate(_ bytesPerSecond: Double) -> String {
        let units = ["B", "K", "M", "G"]
        var amount = max(bytesPerSecond, 0)
        var unit = 0
        while amount >= 1024, unit < units.count - 1 {
            amount /= 1024
            unit += 1
        }
        if unit == 0 {
            return String(format: "%.0fB/s", amount)
        }
        return String(format: amount >= 10 ? "%.0f%@/s" : "%.1f%@/s", amount, units[unit])
    }

    public static func tokens(_ value: Int64) -> String {
        let number = Double(value)
        if number >= 1_000_000_000 {
            return String(format: "%.2fB", number / 1_000_000_000)
        }
        if number >= 1_000_000 {
            return String(format: "%.2fM", number / 1_000_000)
        }
        if number >= 1_000 {
            return String(format: "%.1fK", number / 1_000)
        }
        return "\(value)"
    }

    public static func money(_ value: Double, currency: String) -> String {
        let code = currency.uppercased()
        if code == "USD" {
            return String(format: "$%.2f", value)
        }
        if code == "CNY" {
            return String(format: "¥%.2f", value)
        }
        return String(format: "%.2f %@", value, code)
    }

    public static func relativeReset(_ date: Date, now: Date = Date()) -> String {
        let seconds = Int(date.timeIntervalSince(now))
        if seconds <= 0 { return "reset due" }
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        if days > 0 { return "resets in \(days)d \(hours)h" }
        if hours > 0 { return "resets in \(hours)h \(minutes)m" }
        return "resets in \(max(minutes, 1))m"
    }

    private static func byteCount(_ value: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var amount = max(value, 0)
        var unit = 0
        while amount >= 1024, unit < units.count - 1 {
            amount /= 1024
            unit += 1
        }
        if unit == 0 {
            return String(format: "%.0f %@", amount, units[unit])
        }
        return String(format: amount >= 10 ? "%.0f %@" : "%.1f %@", amount, units[unit])
    }
}
