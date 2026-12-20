import AppKit
import SwiftUI
import PulseBarCore

struct DashboardView: View {
    @ObservedObject var model: MonitorModel
    var openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    systemSection
                    diskSection
                    aiSection
                    sshSection
                }
                .padding(14)
            }
            Divider()
            footer
        }
        .frame(width: 380, height: 560)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("PulseBar")
                    .font(.headline)
                Text(model.isRefreshingRemote ? "Refreshing accounts and servers…" : refreshLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh") { model.refreshRemote() }
                .disabled(model.isRefreshingRemote)
        }
        .padding(12)
    }

    private var refreshLabel: String {
        guard let last = model.lastRefresh else { return "Local meters update every second" }
        return "Accounts updated \(Formatters.relativeAge(last))"
    }

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("This Mac")
            meter(title: "CPU", value: model.system.cpu.usagePercent, detail: Formatters.percent(model.system.cpu.usagePercent))
            meter(
                title: "Memory",
                value: model.system.memory.usedPercent,
                detail: "\(Formatters.bytes(model.system.memory.usedBytes)) of \(Formatters.bytes(model.system.memory.totalBytes))"
            )
            if model.system.memory.swapTotalBytes > 0 {
                Text("Swap \(Formatters.bytes(model.system.memory.swapUsedBytes)) of \(Formatters.bytes(model.system.memory.swapTotalBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Label(Formatters.rate(model.system.network.downloadBytesPerSecond), systemImage: "arrow.down")
                Spacer()
                Label(Formatters.rate(model.system.network.uploadBytesPerSecond), systemImage: "arrow.up")
            }
            .font(.callout)
        }
    }

    private var diskSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Disks")
            if model.system.disks.isEmpty {
                Text("No mounted disks found")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.system.disks) { disk in
                meter(
                    title: disk.isInternal ? disk.name : "\(disk.name) · external",
                    value: disk.usedPercent,
                    detail: "\(Formatters.bytes(disk.usedBytes)) of \(Formatters.bytes(disk.totalBytes))"
                )
            }
        }
    }

    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("AI usage")
            ForEach(model.providers) { provider in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(provider.title).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(provider.headline)
                            .font(.caption)
                            .foregroundStyle(provider.status == .error ? Color.red : Color.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    ForEach(provider.windows) { window in
                        if window.disabled {
                            Text("\(window.label): \(window.detail ?? "not applied")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let remaining = window.remainingPercent {
                            meter(
                                title: window.label,
                                value: 100 - remaining,
                                detail: [Formatters.percent(remaining) + " left", window.detail].compactMap { $0 }.joined(separator: " · ")
                            )
                        }
                    }
                    ForEach(provider.lines, id: \.self) { line in
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var sshSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("SSH servers")
            let enabled = model.settings.sshHosts.filter(\.enabled)
            if enabled.isEmpty {
                Text("Turn on hosts in Settings. PulseBar reads ~/.ssh/config and uses your SSH keys.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(model.servers) { server in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(server.alias).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(server.reachable ? (server.remoteHostname ?? server.hostname) : "Unreachable")
                            .font(.caption)
                            .foregroundStyle(server.reachable ? Color.secondary : Color.red)
                    }
                    if let error = server.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    if let cpu = server.cpuPercent {
                        meter(title: "CPU", value: cpu, detail: Formatters.percent(cpu))
                    }
                    if let used = server.memoryUsedBytes, let total = server.memoryTotalBytes, total > 0 {
                        let percent = Double(used) / Double(total) * 100
                        meter(title: "Memory", value: percent, detail: "\(Formatters.bytes(used)) of \(Formatters.bytes(total))")
                    }
                    if let load = server.load1 {
                        Text(String(format: "Load %.2f  %.2f  %.2f", load, server.load5 ?? 0, server.load15 ?? 0))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let down = server.downloadBytesPerSecond, let up = server.uploadBytesPerSecond {
                        Text("↓ \(Formatters.rate(down))   ↑ \(Formatters.rate(up))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(server.disks) { disk in
                        meter(
                            title: disk.mount,
                            value: disk.usedPercent,
                            detail: "\(Formatters.bytes(disk.usedBytes)) of \(Formatters.bytes(disk.totalBytes))"
                        )
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…", action: openSettings)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(10)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func meter(title: String, value: Double, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(detail).foregroundStyle(.secondary)
            }
            .font(.caption)
            ProgressView(value: min(max(value, 0), 100), total: 100)
                .tint(value >= 90 ? .red : value >= 75 ? .orange : .accentColor)
        }
    }
}
