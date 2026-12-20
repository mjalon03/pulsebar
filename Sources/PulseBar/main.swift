import AppKit
import Foundation
import PulseBarCore

if CommandLine.arguments.contains("--dump") {
    dumpSnapshot()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

func dumpSnapshot() {
    let sampler = SystemSampler()
    _ = sampler.sample()
    Thread.sleep(forTimeInterval: 0.4)
    let system = sampler.sample()
    let settings = SettingsStore().load()
    let history = BalanceHistory()

    var lines: [String] = []
    lines.append("cpu \(Formatters.percent(system.cpu.usagePercent))")
    lines.append("memory \(Formatters.bytes(system.memory.usedBytes)) / \(Formatters.bytes(system.memory.totalBytes))")
    lines.append("network down \(Formatters.rate(system.network.downloadBytesPerSecond)) up \(Formatters.rate(system.network.uploadBytesPerSecond))")
    for disk in system.disks {
        let kind = disk.isInternal ? "internal" : "external"
        lines.append("disk \(disk.name) \(kind) \(Formatters.percent(disk.usedPercent)) \(Formatters.bytes(disk.usedBytes)) / \(Formatters.bytes(disk.totalBytes))")
    }

    let providers = [
        CodexUsageReader.read(),
        AntigravityUsageReader.read(),
        OpenAIUsageClient.read(
            adminKey: KeychainStore.get(.openAIAdminKey),
            creditUSD: settings.openaiCreditUSD,
            creditRecordedAt: settings.openaiCreditRecordedAt
        ),
        DeepSeekUsageClient.read(apiKey: KeychainStore.get(.deepSeekAPIKey), history: history),
        GrokCLIUsageReader.read() ?? ProviderUsage(id: "grok-plan", title: "Grok plan", status: .missingSetup, headline: "Grok CLI not found", lines: ["Install grok, then grok login."]),
        GrokAPIUsageClient.read(managementKey: KeychainStore.get(.grokManagementKey), teamID: settings.grokTeamID),
    ]
    for provider in providers {
        lines.append("\(provider.title): \(provider.headline)")
    }

    let hosts = SSHConfig.loadHosts()
    lines.append("ssh hosts discovered: \(hosts.count)")
    for host in hosts.prefix(8) {
        lines.append("ssh \(host.alias) \(host.destination)")
    }
    print(lines.joined(separator: "\n"))
}
