import AppKit
import SwiftUI

/// `Kuralmark --self-test <folder>` downloads the engine and a voice into a fresh folder, reads a sentence
/// and saves it, without a window (the GitHub build runs it). Otherwise the app starts normally.
@main
enum Main {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--self-test") {
            let folder = i + 1 < args.count ? args[i + 1] : NSTemporaryDirectory() + "kuralmark-self-test"
            SelfTest.start(folder: URL(fileURLWithPath: folder, isDirectory: true))
            dispatchMain()
        }
        if let i = args.firstIndex(of: "--screenshot"), i + 2 < args.count {
            let language = i + 3 < args.count ? args[i + 3] : "en"
            Screenshot.start(textFile: URL(fileURLWithPath: args[i + 1]), picture: URL(fileURLWithPath: args[i + 2]),
                             language: language)
        }
        KuralmarkApp.main()
    }
}

struct KuralmarkApp: App {
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        WindowGroup("Kuralmark", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.setup)
                .frame(minWidth: 760, minHeight: 520)
        }
        .defaultSize(width: 980, height: 720)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(model.t("editor.open")) { model.openFile() }
                    .keyboardShortcut("o", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(model.setup)
        }
    }
}
