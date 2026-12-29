# Kuralmark

<img src="assets/AppIcon.png" alt="" width="96" align="right">

A small, free app for Mac and Windows that reads Tamil text aloud in a natural voice, without the internet. Paste or open Tamil text, or open a picture, a scanned page or a PDF and let Kuralmark read the text in it, then press Play and save what you hear as an MP3 or WAV file for a voiceover. The app is available in English and Tamil.

Website: https://satheez.dev/apps/kuralmark/

[![Tests](https://github.com/satheez/kuralmark/actions/workflows/ci.yml/badge.svg)](https://github.com/satheez/kuralmark/actions/workflows/ci.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-5B21B6.svg)](LICENSE)
![Mac and Windows](https://img.shields.io/badge/Mac%20%7C%20Windows-E11D48.svg)

![Kuralmark on a Mac, with a Tamil text ready to read](docs/screenshots/mac.png)

| Windows | Mac, in Tamil |
| --- | --- |
| ![Kuralmark on Windows](docs/screenshots/windows.png) | ![Kuralmark on a Mac with the Tamil interface](docs/screenshots/mac-tamil.png) |

## Why

Windows has one built-in Tamil voice, and it sounds robotic. Good Tamil voices usually live on websites that need an account, an internet connection and often a subscription. Kuralmark uses free, open voices that run on your own computer, so your text never leaves it and the app works on a train or a plane.

## What it does

- **Paste, type or open a text file**, in Tamil. Numbers are read out in Tamil.
- **Read the text in pictures and PDFs.** Open a photo of a page, a scanned page or a PDF (on Windows you can also drop it on the text box), and Kuralmark reads the text in it into the editor, page by page, on your own computer. Read it over and fix any mistakes, then play it or save it like any other text. It reads Tamil, Tamil mixed with English, and Sinhala. Sinhala text can be copied, but Kuralmark only reads Tamil aloud.
- **Play, pause and stop.** Long texts start quickly, because Kuralmark reads them a sentence or two at a time and prepares the next part while you listen.
- **Two voices:** Valli (a woman's voice) and Kumaran (a man's voice). Download one or both.
- **Speed** from 0.5× to 2×.
- **Save as MP3 or WAV**, with short pauses between sentences and longer ones between paragraphs, ready for a video or a podcast. The file name is taken from the first line of the text.
- **Natural pauses:** a full stop, a question mark, the Tamil danda (।) and new lines all get their own pause, and list bullets aren't read out.
- **English and Tamil**, in light and dark.
- **Offline after the first launch.** Nothing you type is sent anywhere.

## The voices and the engine

Kuralmark uses only free, open-source parts whose licences let anyone use and share them:

- **Speech engine: [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.12.40** (Apache 2.0), from the Next-gen Kaldi project. It runs voice models on your computer's own processor, with no graphics card or internet needed. Version 1.12.40 is the last one that includes espeak-ng, which Kuralmark needs for Tamil pronunciation.
- **Voices: Piper Tamil voices by tinisoft** ([woman's voice](https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium), [man's voice](https://huggingface.co/tinisoft/piper-ta_IN-rasa_male-medium)), shared under **CC BY 4.0**, which allows any use, including commercial, as long as the voice is credited. They were trained on the [Rasa dataset](https://arxiv.org/abs/2407.14056) from AI4Bharat at IIT Madras, which was recorded by Tamil voice artists for natural, expressive speech.
- **Pronunciation: [espeak-ng](https://github.com/espeak-ng/espeak-ng)'s Tamil rules** (GPL 3), which turn Tamil letters into the sounds the voices speak.
- **Text from pictures and PDFs: [Tesseract](https://github.com/tesseract-ocr/tesseract)** (Apache 2.0) with its [fast language data](https://github.com/tesseract-ocr/tessdata_fast) for Tamil, English and Sinhala (Apache 2.0). Tesseract is built into the app; the language data downloads the first time you use it.

Other free Tamil voices were left out because their licences don't allow every use (Meta's MMS Tamil voice, for example, is for non-commercial use only), or because they're too slow without a graphics card.

## Install

Download the latest version from the [Releases page](https://github.com/satheez/kuralmark/releases).

### Mac (macOS 14 or later, Apple silicon or Intel)

1. Download **Kuralmark-…-mac.zip**, open it, and drag **Kuralmark** into **Applications**.
2. The first time, macOS says it can't check the app, because Kuralmark isn't registered with Apple's paid developer program. Right-click Kuralmark and choose **Open**, or go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

### Windows (Windows 10 or 11, 64-bit)

1. Download **Kuralmark-…-windows-x64.zip**, unzip it, and open **Kuralmark.exe**.
2. If Windows says it protected your PC, click **More info**, then **Run anyway**.

### First launch

Kuralmark downloads a Tamil voice and the Tamil pronunciation data, about 65 MB, straight from Hugging Face. On a Mac it also downloads the speech engine (about 20 MB, from PyPI). It checks every file against the checksum listed for it, and refuses any file that doesn't match. After that, everything works without the internet.

On a Mac, the first MP3 you save also downloads FFmpeg (the MP3 encoder) from [ffmpeg.martin-riedl.de](https://ffmpeg.martin-riedl.de), checked against its published checksum. WAV needs nothing extra.

The first time you open a picture or a PDF, Kuralmark downloads the text-reading data for the language chosen in Settings (2 to 7 MB) from the Tesseract project on GitHub, checked against its checksum in the same way.

## Questions

**Can I use the audio in my YouTube or Instagram videos?** Yes. The voices' licence (CC BY 4.0) allows any use, including commercial. Credit the voice somewhere, for example in the description: "Voice: Valli (Piper Tamil Rasa voice by tinisoft, CC BY 4.0)".

**A word is read wrongly.** Kuralmark reads Tamil as it is written, using espeak-ng's Tamil rules. Uncommon names and words borrowed from other languages can come out oddly. Writing the word the way it sounds usually fixes it.

**How well does it read text from pictures?** Clear printed text, such as a book page, a printout or a screenshot, comes out almost word for word. Handwriting, very small print, and blurry or tilted photos give more mistakes, so read the text over before you save it. If a page mixes Tamil and English, keep **Settings > Text in pictures and PDFs** on Tamil and English.

**Saving an MP3 fails on Windows.** Kuralmark uses the MP3 encoder that comes with Windows. Some editions of Windows ("N" editions) leave it out. Add the **Media Feature Pack** in **Settings > Apps > Optional features**, or save as WAV.

**Where are the voices kept?** In `~/Library/Application Support/Kuralmark` on a Mac and `%LOCALAPPDATA%\Kuralmark` on Windows. **Settings > Open data folder** shows the folder, and you can remove a voice in Settings.

**Does it send my data anywhere?** No. It only downloads the voices, the pronunciation data, the text-reading data and (on a Mac) the engine and the MP3 encoder, once. Your text, pictures and PDFs are read on your computer.

## Building it yourself

You can build and install Kuralmark from the source code instead of downloading a release.

**Mac** (needs Xcode 16 or later, free from the App Store, and [CMake](https://cmake.org), for example `brew install cmake`):

```bash
git clone https://github.com/satheez/kuralmark.git
cd kuralmark
./mac/build.sh --install
```

This runs the tests, builds Kuralmark.app, copies it to Applications and opens it. The first build also builds Tesseract from its source code, which takes a few minutes; later builds reuse it. An app you build yourself opens without the security warning.

**Windows** (needs the [.NET 10 SDK](https://dotnet.microsoft.com/download)), in PowerShell:

```powershell
git clone https://github.com/satheez/kuralmark.git
cd kuralmark
./windows/build.ps1
./windows/out/x64/Kuralmark.exe
```

More detail, such as how the code is laid out and how to add a voice, is in [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Kuralmark is a window around [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), which does the speaking, with Tamil voices by tinisoft trained on AI4Bharat's [Rasa](https://arxiv.org/abs/2407.14056) dataset, and Tamil pronunciation from [espeak-ng](https://github.com/espeak-ng/espeak-ng). Text in pictures and PDFs is read by [Tesseract](https://github.com/tesseract-ocr/tesseract) with [Leptonica](http://www.leptonica.org). The Windows app plays and saves audio with [NAudio](https://github.com/naudio/NAudio). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Licence

Kuralmark is free and open source under the **MIT License**. Copyright (c) 2026 Satheez. The full text is in [LICENSE](LICENSE).

In plain words, you may:

- use Kuralmark for anything, at home or at work, free of charge;
- copy it and share it with others;
- change it, build on it, and publish or sell your own version.

The one condition is that the copyright line and the licence text stay with every copy, including changed versions. Kuralmark comes **with no warranty**: the authors aren't responsible for any problem it causes.

### What the licence doesn't cover

- **The voices** are tinisoft's, under CC BY 4.0, and the **pronunciation data** is espeak-ng's, under GPL 3. Kuralmark doesn't bundle them; it downloads them on first launch.
- **The speech engine** (sherpa-onnx, Apache 2.0, with ONNX Runtime, MIT) is built into the Windows app and downloaded by the Mac app. **NAudio** (MIT) is built into the Windows app. **Tesseract** (Apache 2.0) and **Leptonica** (a BSD-style licence) are built into both apps, and their language data (Apache 2.0) is downloaded when first needed. **FFmpeg** (GPL 2 or later) is downloaded by the Mac app as a separate program.
- **The audio you make** is yours. Details are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
