import Foundation

public struct CPUSnapshot: Sendable, Equatable {
    public var usagePercent: Double
    public var sampledAt: Date

    public init(usagePercent: Double, sampledAt: Date = Date()) {
        self.usagePercent = usagePercent
        self.sampledAt = sampledAt
    }
}

public struct MemorySnapshot: Sendable, Equatable {
    public var usedBytes: UInt64
    public var totalBytes: UInt64
    public var swapUsedBytes: UInt64
    public var swapTotalBytes: UInt64

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes) * 100
    }

    public init(usedBytes: UInt64, totalBytes: UInt64, swapUsedBytes: UInt64, swapTotalBytes: UInt64) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
    }
}

public struct NetworkSnapshot: Sendable, Equatable {
    public var downloadBytesPerSecond: Double
    public var uploadBytesPerSecond: Double
    public var receivedBytes: UInt64
    public var sentBytes: UInt64

    public init(downloadBytesPerSecond: Double, uploadBytesPerSecond: Double, receivedBytes: UInt64, sentBytes: UInt64) {
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
    }
}

public struct DiskVolume: Sendable, Equatable, Identifiable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var usedBytes: UInt64
    public var totalBytes: UInt64
    public var isInternal: Bool
    public var isRemovable: Bool

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes) * 100
    }

    public init(name: String, path: String, usedBytes: UInt64, totalBytes: UInt64, isInternal: Bool, isRemovable: Bool) {
        self.name = name
        self.path = path
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.isInternal = isInternal
        self.isRemovable = isRemovable
    }
}

public struct SystemSnapshot: Sendable, Equatable {
    public var cpu: CPUSnapshot
    public var memory: MemorySnapshot
    public var network: NetworkSnapshot
    public var disks: [DiskVolume]

    public init(cpu: CPUSnapshot, memory: MemorySnapshot, network: NetworkSnapshot, disks: [DiskVolume]) {
        self.cpu = cpu
        self.memory = memory
        self.network = network
        self.disks = disks
    }
}

public struct RemoteDisk: Sendable, Equatable, Identifiable {
    public var id: String { mount }
    public var mount: String
    public var usedBytes: UInt64
    public var totalBytes: UInt64

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes) * 100
    }

    public init(mount: String, usedBytes: UInt64, totalBytes: UInt64) {
        self.mount = mount
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
    }
}

public struct SSHServerSnapshot: Sendable, Equatable, Identifiable {
    public var id: String { alias }
    public var alias: String
    public var hostname: String
    public var reachable: Bool
    public var error: String?
    public var remoteHostname: String?
    public var cpuPercent: Double?
    public var memoryUsedBytes: UInt64?
    public var memoryTotalBytes: UInt64?
    public var load1: Double?
    public var load5: Double?
    public var load15: Double?
    public var downloadBytesPerSecond: Double?
    public var uploadBytesPerSecond: Double?
    public var disks: [RemoteDisk]
    public var sampledAt: Date?

    public init(
        alias: String,
        hostname: String,
        reachable: Bool,
        error: String? = nil,
        remoteHostname: String? = nil,
        cpuPercent: Double? = nil,
        memoryUsedBytes: UInt64? = nil,
        memoryTotalBytes: UInt64? = nil,
        load1: Double? = nil,
        load5: Double? = nil,
        load15: Double? = nil,
        downloadBytesPerSecond: Double? = nil,
        uploadBytesPerSecond: Double? = nil,
        disks: [RemoteDisk] = [],
        sampledAt: Date? = nil
    ) {
        self.alias = alias
        self.hostname = hostname
        self.reachable = reachable
        self.error = error
        self.remoteHostname = remoteHostname
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.load1 = load1
        self.load5 = load5
        self.load15 = load15
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
        self.disks = disks
        self.sampledAt = sampledAt
    }
}

public struct QuotaWindow: Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var remainingPercent: Double?
    public var resetsAt: Date?
    public var disabled: Bool
    public var detail: String?

    public init(id: String, label: String, remainingPercent: Double?, resetsAt: Date?, disabled: Bool = false, detail: String? = nil) {
        self.id = id
        self.label = label
        self.remainingPercent = remainingPercent
        self.resetsAt = resetsAt
        self.disabled = disabled
        self.detail = detail
    }
}

public struct ProviderUsage: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var status: UsageStatus
    public var headline: String
    public var lines: [String]
    public var windows: [QuotaWindow]
    public var updatedAt: Date?

    public init(
        id: String,
        title: String,
        status: UsageStatus,
        headline: String,
        lines: [String] = [],
        windows: [QuotaWindow] = [],
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.status = status
        self.headline = headline
        self.lines = lines
        self.windows = windows
        self.updatedAt = updatedAt
    }
}

public enum UsageStatus: String, Sendable, Equatable {
    case ready
    case missingSetup
    case unavailable
    case error
}

public struct SSHHost: Sendable, Equatable, Identifiable, Codable {
    public var id: String { alias }
    public var alias: String
    public var hostname: String
    public var user: String?
    public var port: Int?
    public var identityFile: String?
    public var enabled: Bool

    public init(alias: String, hostname: String, user: String? = nil, port: Int? = nil, identityFile: String? = nil, enabled: Bool = false) {
        self.alias = alias
        self.hostname = hostname
        self.user = user
        self.port = port
        self.identityFile = identityFile
        self.enabled = enabled
    }

    public var destination: String {
        if let user, !user.isEmpty {
            return "\(user)@\(hostname)"
        }
        return hostname
    }
}

public struct AppSettings: Sendable, Equatable, Codable {
    public var showCPUPercent: Bool
    public var launchAtLogin: Bool
    public var grokTeamID: String
    public var openaiCreditUSD: Double?
    public var openaiCreditRecordedAt: Date?
    public var sshHosts: [SSHHost]
    public var selectedRunnerID: String

    public init(
        showCPUPercent: Bool = true,
        launchAtLogin: Bool = false,
        grokTeamID: String = "",
        openaiCreditUSD: Double? = nil,
        openaiCreditRecordedAt: Date? = nil,
        sshHosts: [SSHHost] = [],
        selectedRunnerID: String = ""
    ) {
        self.showCPUPercent = showCPUPercent
        self.launchAtLogin = launchAtLogin
        self.grokTeamID = grokTeamID
        self.openaiCreditUSD = openaiCreditUSD
        self.openaiCreditRecordedAt = openaiCreditRecordedAt
        self.sshHosts = sshHosts
        self.selectedRunnerID = selectedRunnerID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showCPUPercent = try container.decodeIfPresent(Bool.self, forKey: .showCPUPercent) ?? true
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        grokTeamID = try container.decodeIfPresent(String.self, forKey: .grokTeamID) ?? ""
        openaiCreditUSD = try container.decodeIfPresent(Double.self, forKey: .openaiCreditUSD)
        openaiCreditRecordedAt = try container.decodeIfPresent(Date.self, forKey: .openaiCreditRecordedAt)
        sshHosts = try container.decodeIfPresent([SSHHost].self, forKey: .sshHosts) ?? []
        selectedRunnerID = try container.decodeIfPresent(String.self, forKey: .selectedRunnerID) ?? ""
    }
}

public enum SecretKey: String, CaseIterable, Sendable {
    case openAIAdminKey = "openai-admin-key"
    case deepSeekAPIKey = "deepseek-api-key"
    case grokManagementKey = "grok-management-key"
}
