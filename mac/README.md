# Kuralmark for Mac

Swift and SwiftUI, built with Swift Package Manager. Needs macOS 14 or later.

| Target | What it is |
| --- | --- |
| `KuralmarkCore` | Everything that isn't a window: reading `shared/`, splitting text into parts, preparing a voice, WAV files, download checks |
| `KuralmarkCoreTests` | Runs the cases in `../shared/tests`, the same ones the Windows app's tests run |
| `CSherpa` | A small C bridge that opens the sherpa-onnx engine library at run time and calls it |
| `Kuralmark` | The app |

`./build.sh` tests and builds `build/Kuralmark.app`; `--run` opens it, `--install` copies it to Applications, and `--zip` makes a release zip in `../dist`. You can also open `Package.swift` in Xcode.

The engine isn't part of the app. On first launch Kuralmark downloads sherpa-onnx 1.12.40 (the `sherpa-onnx-core` package from PyPI, checked against the SHA-256 in `shared/engine.json`) and keeps its two libraries in its own folder.

`Kuralmark --self-test <folder>` downloads the engine, the pronunciation data and the default voice into the folder, reads a Tamil sentence and saves it as WAV and MP3. It writes `self-test.log`. The GitHub build runs it.

Kuralmark keeps its engine and voices in `~/Library/Application Support/Kuralmark`. Set `KURALMARK_HOME` to use another folder.
