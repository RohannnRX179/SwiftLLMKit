import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var newKey = ""
    @State private var message: String?

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            Form {
                Section("Provider") {
                    Picker("Provider", selection: $settings.provider) {
                        ForEach(ProviderChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                #if DEBUG
                if settings.provider == .groq {
                    Section {
                        Toggle("Print traffic to Xcode console", isOn: $settings.logTraffic)
                    } header: {
                        Text("Debugging")
                    } footer: {
                        Text("Shows each request's JSON, the raw stream and the decoded events. Debug builds only; the API key is redacted.")
                    }
                }
                #endif

                if settings.provider == .groq {
                    Section {
                        TextField("Model", text: $settings.model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                        Button("Reset to \(AppSettings.defaultModel)") { settings.model = AppSettings.defaultModel }
                            .font(.footnote)
                    } header: {
                        Text("Model")
                    }

                    Section {
                        LabeledContent("Status", value: settings.keySourceDescription)
                        SecureField("Paste your Groq API key", text: $newKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Save to Keychain") { save() }
                            .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
                        if settings.hasKey {
                            Button("Delete key", role: .destructive) { delete() }
                        }
                        if let message {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("API key")
                    } footer: {
                        Text("Stored in the Keychain on this device only (never backed up or synced) and never shown again. Get a free key at console.groq.com. A production app should use a proxy so it never holds a key.")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func save() {
        do {
            try settings.saveKey(newKey)
            newKey = ""
            message = "Saved."
        } catch {
            message = "Couldn't save: \(error)"
        }
    }

    private func delete() {
        do {
            try settings.deleteKey()
            message = "Deleted."
        } catch {
            message = "Couldn't delete: \(error)"
        }
    }
}
