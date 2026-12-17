# Security

If you find a security problem in Kuralmark, please don't open a public issue. Use **Report a vulnerability** on the repository's Security tab, and I'll reply there.

## What Kuralmark does to stay safe

- It downloads the voices and the pronunciation data from Hugging Face at a fixed revision, over HTTPS, and refuses any file whose hash doesn't match the one Hugging Face lists for it.
- On a Mac, it downloads the speech engine from PyPI and refuses it unless its SHA-256 matches the one written in `shared/engine.json`. It downloads FFmpeg only from its publisher's site and refuses it unless it matches the checksum published next to it.
- It runs FFmpeg with a list of arguments, never through a shell.
- Your text is read on your own computer and never sent anywhere.
- It keeps everything (voices, engine, settings) in its own folder.
