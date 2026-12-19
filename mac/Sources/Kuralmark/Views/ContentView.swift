import AppKit
import KuralmarkCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    var body: some View {
        VStack(spacing: 0) {
            TitleBand()
            if model.needsSetup {
                ScrollView {
                    SetupCard()
                        .frame(maxWidth: 560)
                        .padding(32)
                }
            } else {
                VStack(spacing: 14) {
                    EditorToolbar()
                    if model.voiceMissing { VoiceMissingBar() }
                    if model.isReading { ReadingBar() }
                    TextArea()
                    PlayBar()
                }
                .padding(20)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct TitleBand: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.t("app.name"))
                    .font(.system(size: 22, weight: .bold))
                Text(model.t("app.tagline"))
                    .font(.system(size: 13))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            Spacer()
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(.white.opacity(0.18)))
            }
            .buttonStyle(.plain)
            .help(model.t("settings.title"))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(Theme.gradient)
    }
}

private struct SetupCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text(model.t("setup.title"))
                    .font(.title2.bold())
                Text(model.t("setup.body", ["size": String(setup.megabytesNeeded(model.voice))]))
                    .fixedSize(horizontal: false, vertical: true)
                switch setup.status {
                case .working(_, let fraction):
                    if let fraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Text(model.setupMessage).foregroundStyle(.secondary)
                case .failed:
                    Text(model.setupMessage).foregroundStyle(.red)
                    Button(model.t("setup.retry")) { model.download() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.brand)
                case .idle:
                    Button(model.t("setup.download")) { model.download() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(Theme.brand)
                }
            }
        }
    }
}

private struct EditorToolbar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    var body: some View {
        HStack(spacing: 10) {
            Button { model.openFile() } label: { Label(model.t("editor.open"), systemImage: "doc") }
                .fixedSize()
                .disabled(model.isReading)
                .help(model.t("editor.kinds"))
            Button { model.paste() } label: { Label(model.t("editor.paste"), systemImage: "doc.on.clipboard") }
                .fixedSize()
            Button { model.clear() } label: { Label(model.t("editor.clear"), systemImage: "xmark.circle") }
                .fixedSize()
                .disabled(model.text.isEmpty)
            Spacer(minLength: 16)
            Picker(model.t("voice.label"), selection: $model.voiceID) {
                ForEach(model.files.engine.voices) { voice in
                    Text(model.t(voice.label) + " · " + model.t(voice.detail)).tag(voice.id)
                }
            }
            .frame(minWidth: 180, maxWidth: 260)
            Text(model.t("speed.label"))
                .fixedSize()
            // No step here: a stepped slider draws a tick for every step. The value is rounded instead.
            Slider(value: Binding(get: { model.speed }, set: { value in
                let step = model.rules.speed.step
                model.speed = (value / step).rounded() * step
            }), in: model.rules.speed.min...model.rules.speed.max)
                .frame(width: 140)
            Text(model.speedLabel)
                .monospacedDigit()
                .frame(width: 46, alignment: .leading)
        }
    }
}

private struct VoiceMissingBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(Theme.brand)
            Text(setup.isWorking ? model.setupMessage
                 : model.t("voice.missing", ["size": String(setup.megabytesNeeded(model.voice))]))
            Spacer()
            Button(model.t("voice.download")) { model.download() }
                .disabled(setup.isWorking)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.brand.opacity(0.1)))
    }
}

/// While text is read from a picture or PDF: which page, and a way to stop.
private struct ReadingBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.viewfinder")
                .foregroundStyle(Theme.brand)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.readingMessage)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let fraction = model.readingFraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            Spacer()
            Button(model.t("save.cancel")) { model.cancelReading() }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.brand.opacity(0.1)))
    }
}

private struct TextArea: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.text)
                    .font(.system(size: 18))
                    .lineSpacing(6)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                if model.text.isEmpty {
                    Text(model.t("editor.placeholder"))
                        .font(.system(size: 18))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
            HStack {
                Text(model.countText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.error.isEmpty {
                    Text(model.error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.trailing)
                } else if !model.notice.isEmpty {
                    Text(model.notice)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }
}

private struct PlayBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var setup: Setup

    var body: some View {
        HStack(spacing: 12) {
            Button { model.playOrPause() } label: {
                Label(model.playLabel, systemImage: model.playState == .playing ? "pause.fill" : "play.fill")
                    .frame(minWidth: 90)
            }
            .buttonStyle(GradientButtonStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.voiceMissing || model.playState == .preparing)

            Button { model.stop() } label: { Image(systemName: "stop.fill") }
                .controlSize(.large)
                .keyboardShortcut(".", modifiers: .command)
                .disabled(model.playState == .idle)
                .help(model.t("play.stop"))

            VStack(alignment: .leading, spacing: 4) {
                Text(model.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if model.playState != .idle {
                    ProgressView(value: model.partFraction)
                        .frame(maxWidth: 220)
                }
            }

            Spacer()

            if !model.saveStatus.isEmpty {
                Text(model.saveStatus)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if model.savedFile != nil && !model.isSaving {
                Button(model.t("save.show.mac")) { model.showSavedFile() }
                    .buttonStyle(.link)
            }
            if model.isSaving {
                Button(model.t("save.cancel")) { model.cancelSave() }
            } else {
                Button { model.save(mp3: true) } label: { Label(model.t("save.mp3"), systemImage: "square.and.arrow.down") }
                    .controlSize(.large)
                    .disabled(model.voiceMissing)
                Button(model.t("save.wav")) { model.save(mp3: false) }
                    .controlSize(.large)
                    .disabled(model.voiceMissing)
            }
        }
    }
}

/// The Play button: white on the brand gradient, like the Windows app.
private struct GradientButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.gradient))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}
