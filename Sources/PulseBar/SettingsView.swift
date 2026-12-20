import SwiftUI
import PulseBarCore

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
            }

            Section("OpenAI API") {
                SecureField(KeychainStore.get(.openAIAdminKey).isEmpty ? "Admin API key" : "Admin API key saved — paste to replace", text: $openAIKey)
                TextField("Credit balance on the Billing page, USD", text: $creditText)
                Text("OpenAI reports usage and spend with an Admin key. It does not report remaining credit, so the balance you enter is the starting point for the estimate.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("DeepSeek API") {
                SecureField(KeychainStore.get(.deepSeekAPIKey).isEmpty ? "API key" : "API key saved — paste to replace", text: $deepSeekKey)
            }

            Section("Grok API") {
                SecureField(KeychainStore.get(.grokManagementKey).isEmpty ? "Management key" : "Management key saved — paste to replace", text: $grokKey)
                TextField("Team ID", text: $draft.grokTeamID)
                Text("The Grok plan limit is read from the grok CLI when it is installed and signed in. API prepaid balance needs a Management key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("SSH servers") {
                Text("Hosts come from ~/.ssh/config. Monitoring uses key-based login and does not ask for a password.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
}
