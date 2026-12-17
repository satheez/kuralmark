# Kuralmark for Windows

C# and WPF on .NET 10, with Windows 11's Fluent look.

| Project | What it is |
| --- | --- |
| `Kuralmark.Core` | Everything that isn't a window: reading `shared/`, splitting text into parts, preparing and downloading voices, the speech engine, WAV files |
| `Kuralmark.Tests` | Runs the cases in `../shared/tests`, the same ones the Mac app's tests run |
| `Kuralmark` | The app: playing with NAudio, saving MP3 with Windows' own encoder |

Build with `./build.ps1` (add `-Zip` for a release zip). The speech engine, sherpa-onnx 1.12.40, comes from its NuGet package and is built into the app.

`Kuralmark.exe --self-test <folder>` downloads the pronunciation data and the default voice into the folder, reads a Tamil sentence and saves it as WAV and MP3. It writes `self-test.log`. The GitHub build runs it.

Kuralmark keeps its settings and voices in `%LOCALAPPDATA%\Kuralmark`. If the Windows user name has letters the engine can't open files under (Tamil letters, for example), it uses a folder under `%ProgramData%\Kuralmark` instead. Set `KURALMARK_HOME` to use another folder.
