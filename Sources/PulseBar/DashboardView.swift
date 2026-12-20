import AppKit
import SwiftUI
import PulseBarCore

struct DashboardView: View {
    @ObservedObject var model: MonitorModel
    var openSettings: () -> Void
    @State private var expandedID: String?

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    macGrid
                    diskList
                    aiGrid
                    serverList
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
            footer
        }
        .frame(width: 400, height: 540)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack {
            Text("PulseBar")
                .font(.headline)
            Spacer()
            Button {
                model.refreshRemote()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isRefreshingRemote)
            .help("Refresh")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var macGrid: some View {
        let disk = primaryDisk
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            MetricTile(label: "CPU", value: Formatters.percent(model.system.cpu.usagePercent), used: model.system.cpu.usagePercent)
            MetricTile(label: "Memory", value: Formatters.percent(model.system.memory.usedPercent), used: model.system.memory.usedPercent)
            MetricTile(
                label: "Network",
                value: "↓ \(Formatters.compactRate(model.system.network.downloadBytesPerSecond))",
                caption: "↑ \(Formatters.compactRate(model.system.network.uploadBytesPerSecond))",
                used: nil
            )
            MetricTile(
                label: "Disk",
                value: disk.map { Formatters.percent($0.usedPercent) } ?? "—",
                used: disk?.usedPercent
            )
        }
    }

    private var diskList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.system.disks) { disk in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(disk.isInternal ? disk.name : disk.name)
                            .font(.caption)
                        if !disk.isInternal {
                            Text("External")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Formatters.bytes(disk.usedBytes)) / \(Formatters.bytes(disk.totalBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    MeterBar(used: disk.usedPercent, kind: .load)
                }
            }
        }
    }

    private var aiGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("AI")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(model.providers) { provider in
                    let tile = AITileModel(provider: provider)
                    Button {
                        expandedID = expandedID == provider.id ? nil : provider.id
                    } label: {
                        AITile(tile: tile, expanded: expandedID == provider.id)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var serverList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Servers")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if model.servers.isEmpty {
                Text("No servers on")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(model.servers) { server in
                ServerTile(server: server)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings", action: openSettings)
                .buttonStyle(.borderless)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var primaryDisk: DiskVolume? {
        model.system.disks.first(where: \.isInternal) ?? model.system.disks.first
    }
}

private struct MetricTile: View {
    var label: String
    var value: String
    var caption: String? = nil
    var used: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let caption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            if let used {
                MeterBar(used: used, kind: .load)
            } else {
                Color.clear.frame(height: 4)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct AITile: View {
    var tile: AITileModel
    var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tile.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(tile.caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(tile.value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(tile.valueColor)
            if let used = tile.used {
                MeterBar(used: used, kind: .remaining(tile.remaining))
            } else {
                Capsule().fill(.quaternary).frame(height: 4)
            }
            if expanded, let detail = tile.detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(tile.setup ? 0.35 : 0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct ServerTile: View {
    var server: SSHServerSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(server.alias)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(server.reachable ? "Online" : "Offline")
                    .font(.caption2)
                    .foregroundStyle(server.reachable ? Color.secondary : Color.red)
            }
            if server.reachable {
                HStack(spacing: 10) {
                    miniMeter("CPU", server.cpuPercent)
                    miniMeter("Memory", memoryPercent)
                }
            } else if let error = server.error {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var memoryPercent: Double? {
        guard let used = server.memoryUsedBytes, let total = server.memoryTotalBytes, total > 0 else { return nil }
        return Double(used) / Double(total) * 100
    }

    private func miniMeter(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                Spacer()
                Text(value.map(Formatters.percent) ?? "—")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            MeterBar(used: value ?? 0, kind: .load)
        }
    }
}

private struct MeterBar: View {
    enum Kind {
        case load
        case remaining(Double?)
    }

    var used: Double
    var kind: Kind

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(color)
                    .frame(width: max(4, proxy.size.width * min(max(used, 0), 100) / 100))
            }
        }
        .frame(height: 4)
    }

    private var color: Color {
        switch kind {
        case .load:
            if used >= 90 { return .red }
            if used >= 75 { return .orange }
            return .accentColor
        case .remaining(let remaining):
            guard let remaining else { return .accentColor }
            if remaining < 20 { return .red }
            if remaining < 50 { return .orange }
            return .accentColor
        }
    }
}

private struct AITileModel {
    var name: String
    var value: String
    var caption: String
    var used: Double?
    var remaining: Double?
    var detail: String?
    var setup: Bool
    var valueColor: Color

    init(provider: ProviderUsage) {
        name = provider.title
        setup = provider.status == .missingSetup

        if provider.status == .missingSetup {
            value = "—"
            caption = "Setup"
            detail = provider.lines.first ?? provider.headline
            valueColor = .secondary
            return
        }
        if provider.status == .error {
            value = "—"
            caption = "Error"
            detail = provider.headline
            valueColor = .red
            return
        }

        let windows = provider.windows.filter { !$0.disabled && $0.remainingPercent != nil }
        if let tightest = windows.min(by: { ($0.remainingPercent ?? 100) < ($1.remainingPercent ?? 100) }),
           let remainingPercent = tightest.remainingPercent {
            remaining = remainingPercent
            used = max(0, 100 - remainingPercent)
            value = Formatters.percent(remainingPercent)
            caption = Self.shortWindow(tightest.label)
            detail = tightest.detail
        } else {
            value = Self.compactHeadline(provider.headline)
            caption = Self.caption(for: provider)
            detail = provider.lines.first
        }

        if let remaining {
            if remaining < 20 { valueColor = .red }
            else if remaining < 50 { valueColor = .orange }
            else { valueColor = .primary }
        } else if provider.status == .unavailable {
            valueColor = .secondary
        } else {
            valueColor = .primary
        }
    }

    private static func shortWindow(_ label: String) -> String {
        let lower = label.lowercased()
        if lower.contains("5") || lower.contains("five") { return "5h left" }
        if lower.contains("week") { return "week left" }
        return "left"
    }

    private static func caption(for provider: ProviderUsage) -> String {
        switch provider.id {
        case "openai": return "API"
        case "deepseek": return "balance"
        case "grok-api": return "prepaid"
        case "grok-plan": return "plan"
        default: return provider.status == .unavailable ? "Waiting" : "usage"
        }
    }

    private static func compactHeadline(_ headline: String) -> String {
        if let money = headline.split(separator: " ").first, money.hasPrefix("$") || money.hasPrefix("¥") {
            return String(money)
        }
        if headline.count <= 10 { return headline }
        return headline.split(separator: " ").prefix(2).joined(separator: " ")
    }
}
