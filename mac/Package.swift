// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Kuralmark",
    platforms: [.macOS(.v14)],
    targets: [
        // A small C bridge that opens the sherpa-onnx speech engine library, which the app downloads
        // on first launch, and calls it.
        .target(
            name: "CSherpa",
            path: "Sources/CSherpa"
        ),
        // A small C bridge that opens the Tesseract text-recognition library built into the app
        // (scripts/build-tesseract.sh) and reads text from pictures and PDFs with it.
        .target(
            name: "CTesseract",
            path: "Sources/CTesseract"
        ),
        // The rules shared with the Windows app (shared/): splitting text into parts, speed, file names,
        // preparing a voice, WAV files and download checks. Foundation and CryptoKit only, with tests.
        .target(
            name: "KuralmarkCore",
            path: "Sources/KuralmarkCore"
        ),
        // The Mac app.
        .executableTarget(
            name: "Kuralmark",
            dependencies: ["KuralmarkCore", "CSherpa", "CTesseract"],
            path: "Sources/Kuralmark"
        ),
        // Runs the cases in shared/tests, the same ones the Windows tests run.
        .testTarget(
            name: "KuralmarkCoreTests",
            dependencies: ["KuralmarkCore"],
            path: "Tests/KuralmarkCoreTests"
        ),
    ]
)
