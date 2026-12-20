import AppKit
import SwiftUI
import PulseBarCore
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: MonitorModel
    @State private var draft: AppSettings
    @State private var openAIKey = ""
    @State private var deepSeekKey = ""
    @State private var grokKey = ""
    @State private var creditText = ""
    @State private var savedMessage = ""

    init(model: MonitorModel) {
        self.model = model
        _draft = State(initialValue: model.settings)
        if let credit = model.settings.openaiCreditUSD {
            _creditText = State(initialValue: String(format: "%.2f", credit))
        }
    }

    var body: some View {
        Form {
            Section("Menu bar") {
                Toggle("Show CPU percent beside the runner", isOn: $draft.showCPUPercent)
                Toggle("Open PulseBar at login", isOn: $draft.launchAtLogin)
                Picker("Runner", selection: $draft.selectedRunnerID) {
                    Text("PulseBar cat").tag("")
                    ForEach(model.runners) { runner in
                        Text(runner.name).tag(runner.id)
                    }
                }
                .onChange(of: draft.selectedRunnerID) { _, newValue in
                    model.selectRunner(newValue)
                }
                Button("Import RunCat runner…") { importRunner() }
                if let selected = model.runners.first(where: { $0.id == draft.selectedRunnerID }) {
                    HStack {
                        Text(selected.author.isEmpty ? "\(selected.frameCount) frames" : "\(selected.author) · \(selected.frameCount) frames")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Remove") {
                            model.removeRunner(selected.id)
                            draft.selectedRunnerID = ""
                        }
                    }
                }
                if !savedMessage.isEmpty, savedMessage != "Saved" {
                    Text(savedMessage).foregroundStyle(.secondary)
                }
            }

            Section("Subscriptions") {
                subscriptionRow(id: "chatgpt", command: "codex login")
                subscriptionRow(id: "antigravity", command: "agy login")
                subscriptionRow(id: "grok-plan", command: "grok login")
                Button("Refresh usage") { model.refreshRemote() }
            }

            Section("OpenAI API") {
                SecureField(KeychainStore.get(.openAIAdminKey).isEmpty ? "Admin API key" : "Admin API key saved", text: $openAIKey)
                TextField("Billing balance, USD", text: $creditText)
            }

            Section("DeepSeek API") {
                SecureField(KeychainStore.get(.deepSeekAPIKey).isEmpty ? "API key" : "API key saved — paste to replace", text: $deepSeekKey)
            }

            Section("Grok API") {
                SecureField(KeychainStore.get(.grokManagementKey).isEmpty ? "Management key" : "Management key saved — paste to replace", text: $grokKey)
                TextField("Team ID", text: $draft.grokTeamID)
            }

            Section("SSH servers") {
                if draft.sshHosts.isEmpty {
                    Text("No hosts found.")
                        .foregroundStyle(.secondary)
                }
                ForEach($draft.sshHosts) { $host in
                    Toggle(isOn: $host.enabled) {
                        VStack(alignment: .leading) {
                            Text(host.alias)
                            Text(host.destination)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Reload ~/.ssh/config") {
                    model.rediscoverSSHHosts()
                    draft = model.settings
                }
            }

            Section {
                Button("Save") { save() }
                if !savedMessage.isEmpty {
                    Text(savedMessage).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 620)
        .padding(8)
    }

    private func save() {
        do {
            if !openAIKey.isEmpty { try KeychainStore.set(openAIKey, for: .openAIAdminKey) }
            if !deepSeekKey.isEmpty { try KeychainStore.set(deepSeekKey, for: .deepSeekAPIKey) }
            if !grokKey.isEmpty { try KeychainStore.set(grokKey, for: .grokManagementKey) }
            let trimmed = creditText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                draft.openaiCreditUSD = nil
                draft.openaiCreditRecordedAt = nil
            } else if let value = Double(trimmed) {
                if draft.openaiCreditUSD != value {
                    draft.openaiCreditRecordedAt = Date()
                }
                draft.openaiCreditUSD = value
            }
            model.saveSettings(draft)
            openAIKey = ""
            deepSeekKey = ""
            grokKey = ""
            savedMessage = "Saved"
        } catch {
            savedMessage = error.localizedDescription
        }
    }

    private func subscriptionRow(id: String, command: String) -> some View {
        let provider = model.providers.first { $0.id == id }
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(provider?.title ?? id)
                Text(provider?.headline ?? "Checking…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(command)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
    }

    private func importRunner() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .png, .folder]
        panel.message = "Choose a RunCat runner zip, or PNG frames that are 36 px tall."
        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        do {
            let runner: ImportedRunner
            if panel.urls.count > 1, panel.urls.allSatisfy({ $0.pathExtension.lowercased() == "png" }) {
                runner = try model.runnerLibrary.importFrames(
                    panel.urls,
                    name: "Imported runner",
                    author: "",
                    isTemplate: true
                )
                model.runners = model.runnerLibrary.list()
                model.selectRunner(runner.id)
            } else {
                runner = try model.importRunner(from: url)
            }
            draft.selectedRunnerID = runner.id
            savedMessage = "Imported \(runner.name)"
        } catch {
            savedMessage = error.localizedDescription
        }
    }
}
