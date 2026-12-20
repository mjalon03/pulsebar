import Foundation
import PulseBarCore
import ServiceManagement

@MainActor
final class MonitorModel: ObservableObject {
    @Published var system = SystemSnapshot(
        cpu: CPUSnapshot(usagePercent: 0),
        memory: MemorySnapshot(usedBytes: 0, totalBytes: 0, swapUsedBytes: 0, swapTotalBytes: 0),
        network: NetworkSnapshot(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0, receivedBytes: 0, sentBytes: 0),
        disks: []
    )
    @Published var providers: [ProviderUsage] = []
    @Published var servers: [SSHServerSnapshot] = []
    @Published var settings: AppSettings
    @Published var lastRefresh: Date?
    @Published var isRefreshingRemote = false
    @Published var runners: [ImportedRunner] = []

    private let sampler = SystemSampler()
    private let settingsStore = SettingsStore()
    private let history = BalanceHistory()
    let runnerLibrary = RunnerLibrary()
    private var systemTimer: Timer?
    private var remoteTimer: Timer?
    private var diskTick = 0

    init() {
        var loaded = settingsStore.load()
        loaded = settingsStore.mergedWithDiscoveredHosts(loaded, discovered: SSHConfig.loadHosts())
        settings = loaded
        settingsStore.save(loaded)
        providers = placeholderProviders()
        runners = runnerLibrary.list()
    }

    func start() {
        _ = sampler.sampleCPU()
        refreshSystem()
        refreshRemote()
        systemTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSystem()
            }
        }
        remoteTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshRemote()
            }
        }
    }

    func refreshSystem() {
        diskTick += 1
        var next = system
        next.cpu = sampler.sampleCPU()
        next.memory = sampler.sampleMemory()
        next.network = sampler.sampleNetwork()
        if diskTick % 5 == 1 || next.disks.isEmpty {
            next.disks = sampler.sampleDisks()
        }
        system = next
    }

    func refreshRemote() {
        guard !isRefreshingRemote else { return }
        isRefreshingRemote = true
        let settings = self.settings
        let history = self.history
        Task.detached {
            let chatGPT = CodexUsageReader.read()
            let antigravity = AntigravityUsageReader.read()
            let openAI = OpenAIUsageClient.read(
                adminKey: KeychainStore.get(.openAIAdminKey),
                creditUSD: settings.openaiCreditUSD,
                creditRecordedAt: settings.openaiCreditRecordedAt
            )
            let deepSeek = DeepSeekUsageClient.read(apiKey: KeychainStore.get(.deepSeekAPIKey), history: history)
            let grokPlan = GrokCLIUsageReader.read()
            let grokAPI = GrokAPIUsageClient.read(
                managementKey: KeychainStore.get(.grokManagementKey),
                teamID: settings.grokTeamID
            )
            var providers = [chatGPT, antigravity, openAI, deepSeek]
            if let grokPlan {
                providers.append(grokPlan)
            } else {
                providers.append(
                    ProviderUsage(
                        id: "grok-plan",
                        title: "Grok plan",
                        status: .missingSetup,
                        headline: "Grok CLI not found",
                        lines: ["Install grok and run grok login, then grok usage --json can report the plan limit."]
                    )
                )
            }
            providers.append(grokAPI)

            let enabled = settings.sshHosts.filter(\.enabled)
            let servers = enabled.map { SSHSampler.sample(host: $0) }

            await MainActor.run {
                self.providers = providers
                self.servers = servers
                self.lastRefresh = Date()
                self.isRefreshingRemote = false
            }
        }
    }

    func saveSettings(_ next: AppSettings) {
        settings = next
        settingsStore.save(next)
        applyLaunchAtLogin(next.launchAtLogin)
        refreshRemote()
    }

    func rediscoverSSHHosts() {
        let merged = settingsStore.mergedWithDiscoveredHosts(settings, discovered: SSHConfig.loadHosts())
        saveSettings(merged)
    }

    func importRunner(from url: URL) throws -> ImportedRunner {
        let runner = try runnerLibrary.importItem(at: url)
        runners = runnerLibrary.list()
        var next = settings
        next.selectedRunnerID = runner.id
        saveSettings(next)
        return runner
    }

    func selectRunner(_ id: String) {
        var next = settings
        next.selectedRunnerID = id
        saveSettings(next)
    }

    func removeRunner(_ id: String) {
        runnerLibrary.remove(id: id)
        runners = runnerLibrary.list()
        if settings.selectedRunnerID == id {
            selectRunner("")
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Launch at login only works from the built .app bundle.
        }
    }

    private func placeholderProviders() -> [ProviderUsage] {
        [
            ProviderUsage(id: "chatgpt", title: "ChatGPT", status: .unavailable, headline: "Checking…"),
            ProviderUsage(id: "antigravity", title: "Antigravity", status: .unavailable, headline: "Checking…"),
            ProviderUsage(id: "openai", title: "OpenAI API", status: .unavailable, headline: "Checking…"),
            ProviderUsage(id: "deepseek", title: "DeepSeek API", status: .unavailable, headline: "Checking…"),
            ProviderUsage(id: "grok-plan", title: "Grok plan", status: .unavailable, headline: "Checking…"),
            ProviderUsage(id: "grok-api", title: "Grok API", status: .unavailable, headline: "Checking…"),
        ]
    }
}
