# Third-party notices

Kuralmark is MIT-licensed (see LICENSE). The speech engine, the voices, the pronunciation data and the text-reading engine and data are other people's work, under their own licences. They are listed here.

## Downloaded on first launch

Kuralmark doesn't ship these inside the app. When you first launch it, it downloads them from their publishers into its own folder, and checks every file against the checksum the publisher lists before using it.

| What | What Kuralmark uses it for | Licence | Downloaded from |
| --- | --- | --- | --- |
| Tamil voices "Valli" and "Kumaran" ([piper-ta_IN-rasa_female-medium](https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium), [piper-ta_IN-rasa_male-medium](https://huggingface.co/tinisoft/piper-ta_IN-rasa_male-medium)) by tinisoft | The voice models that speak the text | CC BY 4.0 | huggingface.co |
| [espeak-ng](https://github.com/espeak-ng/espeak-ng) pronunciation data (the Tamil rules and dictionary, and the shared phoneme tables) | Turns Tamil letters into speech sounds for the voices | GPL 3 or later | huggingface.co/csukuangfj (a copy packaged for sherpa-onnx) |
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.12.40 (Mac only) | The speech engine | Apache 2.0 | pypi.org (the sherpa-onnx-core package) |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) (Mac only) | Runs the voice models, used by sherpa-onnx | MIT | pypi.org (inside the sherpa-onnx-core package) |
| [FFmpeg](https://ffmpeg.org) (Mac only) | Saves MP3 files | GPL 2 or later | ffmpeg.martin-riedl.de |
| [tessdata_fast](https://github.com/tesseract-ocr/tessdata_fast) 4.1.0 language data for Tamil, English and Sinhala, by the Tesseract project | Reads text in pictures and PDFs, the first time it's needed | Apache 2.0 | raw.githubusercontent.com (the tesseract-ocr/tessdata_fast repository) |

The pronunciation data and FFmpeg are separate files and a separate program that your own copy of Kuralmark downloads and uses, so their licences don't change Kuralmark's. The source for each is linked from its site.

### About the voices

Both voices were trained by tinisoft on the Rasa dataset from AI4Bharat (IIT Madras), and are shared under the Creative Commons Attribution 4.0 licence (https://creativecommons.org/licenses/by/4.0/). Kuralmark doesn't change the voice models. It adds a token list and a few labels that the speech engine needs, made from each voice's own settings file.

Audio you make with Kuralmark is yours to use. If you publish it, crediting the voice is a kind thing to do, for example: "Voice: Valli (Piper Tamil Rasa voice by tinisoft, CC BY 4.0)".

The Rasa dataset paper:

> Praveen Srinivasa Varadhan, Ashwin Sankar, Giri Raju, Mitesh M. Khapra. "Rasa: Building Expressive Speech Synthesis Systems for Indian Languages in Low-resource Settings." Interspeech 2024. https://arxiv.org/abs/2407.14056

## Included in the Windows app

| Library | Licence |
| --- | --- |
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.12.40 (the org.k2fsa.sherpa.onnx package and its native files) | Apache 2.0 |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) (inside the sherpa-onnx native files) | MIT |
| [NAudio](https://github.com/naudio/NAudio) 2.2.1 | MIT |
| [Tesseract](https://github.com/tesseract-ocr/tesseract) 5.0, from version 5.2.0 of the [Tesseract NuGet package](https://github.com/charlesw/tesseract) by Charles Weld (its native files only) | Apache 2.0 |
| [Leptonica](http://www.leptonica.org) 1.82.0 (inside the same package) | Leptonica licence (BSD-style, below) |
| The Microsoft Visual C++ runtime (msvcp140.dll, vcruntime140.dll, vcruntime140_1.dll), which Tesseract needs | Microsoft's terms for redistributable Visual C++ files |

The Windows app draws PDF pages with Windows.Data.Pdf, which comes with Windows.

The Windows app saves MP3 files with the MP3 encoder that comes with Windows.

## Included in the Mac app source

`mac/Sources/CSherpa/include/sherpa_c_api.h` copies a few structure definitions from sherpa-onnx's `c-api.h` (version 1.12.40) so the app can call the engine. That file is Apache 2.0, Copyright (c) 2023 Xiaomi Corporation.

The Mac app uses AVFoundation, CryptoKit, ImageIO and PDFKit, which come with macOS.

## Built into the Mac app

| Library | Licence |
| --- | --- |
| [Tesseract](https://github.com/tesseract-ocr/tesseract) 5.5.5, built from its source code (`mac/scripts/build-tesseract.sh`) | Apache 2.0 |
| [Leptonica](http://www.leptonica.org) 1.87.0, built into the same library | Leptonica licence (BSD-style, below) |

## Licence texts

- Apache 2.0: https://www.apache.org/licenses/LICENSE-2.0
- MIT (ONNX Runtime): https://github.com/microsoft/onnxruntime/blob/main/LICENSE
- MIT (NAudio): https://github.com/naudio/NAudio/blob/master/license.txt
- CC BY 4.0: https://creativecommons.org/licenses/by/4.0/legalcode
- GPL 3: https://www.gnu.org/licenses/gpl-3.0.html

### Leptonica licence

```
Copyright (C) 2001-2020 Leptonica.  All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above
   copyright notice, this list of conditions and the following
   disclaimer in the documentation and/or other materials
   provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED.  IN NO EVENT SHALL ANY
CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY
OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
