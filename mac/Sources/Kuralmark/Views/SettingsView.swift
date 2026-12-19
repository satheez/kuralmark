import AppKit
import KuralmarkCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section(model.t("settings.language")) {
                Picker(model.t("settings.language"), selection: $model.language) {
                    Text(model.t("settings.language.en")).tag("en")
                    Text(model.t("settings.language.ta")).tag("ta")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section(model.t("settings.voices")) {
                ForEach(model.files.engine.voices) { voice in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.t(voice.label)).font(.headline)
                            Text(model.t(voice.detail) + " · "
                                 + (setup.voiceReady(voice.id) ? model.t("settings.installed") : model.t("settings.notInstalled")))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if setup.voiceReady(voice.id) {
                            Button(model.t("settings.remove")) { model.removeVoice(voice.id) }
                        } else {
                            Button(model.t("voice.download")) { model.download(voice) }
                                .disabled(setup.isWorking)
                        }
                    }
                }
                if setup.isWorking || !model.setupMessage.isEmpty {
                    Text(model.setupMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button(model.t("settings.folder")) { model.openDataFolder() }
            }

            Section {
                Picker(model.t("settings.ocr"), selection: $model.ocrChoiceID) {
                    ForEach(model.files.engine.ocr.choices) { choice in
                        Text(model.t(choice.label)).tag(choice.id)
                    }
                }
                .labelsHidden()
                Text(model.t("settings.ocr.detail"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(model.t("settings.ocr"))
            }

            Section(model.t("settings.about")) {
                Text(model.t("settings.version", ["version": version]))
                Text(model.t("credits.body"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 16) {
                    if let notices = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md") {
                        Button(model.t("settings.credits")) { NSWorkspace.shared.open(notices) }
                            .buttonStyle(.link)
                    }
                    if let repo = URL(string: "https://github.com/satheez/kuralmark") {
                        Link("github.com/satheez/kuralmark", destination: repo)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .frame(minHeight: 560)
    }
}
