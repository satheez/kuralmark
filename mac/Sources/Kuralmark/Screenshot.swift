import AppKit
import SwiftUI

/// `Kuralmark --screenshot <text file> <picture.png> [en|ta]` opens the main window with the text and saves a
/// picture of it, for the README. The GitHub screenshots workflow runs it after the self-test has set up a voice.
@MainActor
enum Screenshot {
    private static var window: NSWindow?

    static func start(textFile: URL, picture: URL, language: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = AppModel.shared
        model.language = language
        model.text = (try? String(contentsOf: textFile, encoding: .utf8)) ?? ""

        let view = NSHostingView(rootView: ContentView()
            .environmentObject(model)
            .environmentObject(model.setup)
            .frame(width: 980, height: 680))
        view.frame = NSRect(x: 0, y: 0, width: 980, height: 680)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Kuralmark"
        window.contentView = view
        window.appearance = NSAppearance(named: .aqua)
        window.center()
        window.orderFrontRegardless()
        self.window = window

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            view.layoutSubtreeIfNeeded()
            var code: Int32 = 1
            // Twice the size, so the picture is sharp on high-resolution screens.
            if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                                          pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
                                          samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = view.bounds.size
                view.cacheDisplay(in: view.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    do {
                        try data.write(to: picture)
                        code = 0
                    } catch {
                        print("Couldn't save the picture: \(error.localizedDescription)")
                    }
                }
            }
            exit(code)
        }
        app.run()
    }
}
