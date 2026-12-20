import Foundation

public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "pulsebar.settings.v1"
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> AppSettings {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else {
            return AppSettings()
        }
        return settings
    }

    public func save(_ settings: AppSettings) {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }

    public func mergedWithDiscoveredHosts(_ settings: AppSettings, discovered: [SSHHost]) -> AppSettings {
        var next = settings
        var byAlias = Dictionary(uniqueKeysWithValues: settings.sshHosts.map { ($0.alias, $0) })
        var merged: [SSHHost] = []
        for host in discovered {
            if var existing = byAlias.removeValue(forKey: host.alias) {
                existing.hostname = host.hostname
                existing.user = host.user
                existing.port = host.port
                existing.identityFile = host.identityFile
                merged.append(existing)
            } else {
                merged.append(host)
            }
        }
        // Keep manually added hosts that are no longer in ssh config.
        merged.append(contentsOf: byAlias.values.sorted { $0.alias < $1.alias })
        next.sshHosts = merged
        return next
    }
}
