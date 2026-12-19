# Contributing

## How the repository is laid out

| Folder | What's in it |
| --- | --- |
| `shared/` | What both apps use: how text is split into parts (`text.json`), where the engine, voices and pronunciation data come from (`engine.json`), text in English and Tamil (`strings/`), and test cases (`tests/`) |
| `mac/` | The Mac app: Swift and SwiftUI, built with Swift Package Manager |
| `windows/` | The Windows app: C# and WPF on .NET 10 |
| `scripts/check-shared.mjs` | Checks `shared/` and runs every test case against a small reference version |
| `scripts/make-icon.py` | Draws the app icon (needs Pillow and NumPy) |
| `scripts/make-ocr-samples.py` | Makes the picture and PDF in `shared/tests/ocr` that the self-tests read text from (needs Pillow with Raqm) |
| `mac/scripts/build-tesseract.sh` | Builds the Tesseract library that the Mac app reads text in pictures with (needs CMake) |

The rule: anything both apps must agree on goes in `shared/`, with a test case in `shared/tests/`. Both apps' tests run those same cases, so they can't drift apart.

## How reading aloud works

1. The text is tidied (spaces, line endings) and split into parts of up to 240 characters, at sentence ends where possible. Each part gets a pause after it: 250 ms after a sentence, 400 ms after a line, 700 ms after a paragraph.
2. sherpa-onnx turns each part into speech sounds with espeak-ng's Tamil rules, and the Piper voice model speaks them.
3. The app plays the parts one after another, preparing the next while the current one plays, or writes them into one WAV file. For MP3, the WAV is encoded by FFmpeg on a Mac and by Windows' own encoder on Windows.

Piper voices come as an `.onnx` model and an `.onnx.json` settings file. The first time a voice is downloaded, the app writes a `tokens.txt` from the settings file and adds a few labels to the end of the model, which is what sherpa-onnx needs (`VoiceFiles` in both apps; the cases are in `shared/tests/voice.json`).

## How reading text from pictures works

1. A picture is turned the right way up (as the camera recorded it) and made smaller if it's over 6000 pixels on a side. A PDF page is drawn at 300 dpi, by PDFKit on a Mac and by Windows' own PDF reader on Windows. A TIFF can hold several pages. Each page becomes grey pixels on white paper.
2. Tesseract reads each page in the language chosen in Settings (`tam+eng`, `tam` or `sin`), with the `tessdata_fast` data that the app downloads the first time and checks against the SHA-256 in `shared/engine.json`. The Mac app has Tesseract 5.5.5 built from source (`mac/scripts/build-tesseract.sh`, kept in `mac/.deps`). The Windows app uses Tesseract 5.0 from version 5.2.0 of the Tesseract NuGet package, plus the Visual C++ runtime it needs, in an `ocr` folder next to `Kuralmark.exe`.
3. The text is tidied (`RecognizedText` in both apps; the cases are in `shared/tests/ocr.json`): the invisible joiner Tesseract puts after every Tamil pulli goes, the lines of a paragraph are joined so a printed line break isn't read as a pause, and paragraphs and pages stay apart.

The self-test (`--self-test`, which the GitHub build runs with `KURALMARK_OCR_SAMPLES` set to `shared/tests/ocr`) reads `scan.png` and the two-page `scan.pdf` and checks the text is at least 90% the same as `pages.json`.

## Building

- **Shared:** `node scripts/check-shared.mjs`
- **Mac** (macOS 14+, Xcode 16 or the Swift 6 toolchain, and CMake): `./mac/build.sh` tests and builds `mac/build/Kuralmark.app`. The first build also builds Tesseract, which takes a few minutes. `./mac/build.sh --run` also opens it.
- **Windows** (the .NET 10 SDK): `./windows/build.ps1` tests and builds `windows/out/x64/Kuralmark.exe`.

## Adding text

Add the key to both `shared/strings/en.json` and `shared/strings/ta.json`. The shared check fails if a key is missing from either.

## Adding a voice

Add it to `voices` in `shared/engine.json`, with the Hugging Face repository, a fixed revision (a commit hash), the file names and its approximate size, and add its name and description to both strings files. Only add voices whose licence allows anyone to use and share them, and list the voice in `THIRD_PARTY_NOTICES.md`.

## Making a release

1. Put the new version in `mac/Resources/Info.plist` (`CFBundleShortVersionString` and `CFBundleVersion`) and `windows/Directory.Build.props` (`<Version>`).
2. Add a `## <version>` section at the top of `CHANGELOG.md`.
3. Commit and push, then either press **Run workflow** on GitHub under **Actions > Release**, or push a tag: `git tag v0.1.0 && git push origin v0.1.0`.
4. The release is saved as a draft. Read it over under **Releases**, then press **Publish release**.

The Release workflow checks that the version, the two version numbers and the changelog agree, builds the Mac app (for Apple silicon and Intel) and the Windows app, and adds both zips with their SHA-256 checksums to a GitHub release.

## Updating the screenshots

The README pictures come from real Mac and Windows machines. On GitHub, open **Actions > Screenshots > Run workflow**. It sets up a voice, opens Kuralmark with `.github/screenshot-text.txt` in English and in Tamil, and puts the pictures on the `screenshots` branch. Copy the ones you want into `docs/screenshots` on `main`.

You can take one yourself too: `Kuralmark --screenshot <text file> <picture.png> [en|ta]` (on a Mac, run the program inside `Kuralmark.app/Contents/MacOS`). A voice has to be set up first.
