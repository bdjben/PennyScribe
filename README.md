# PennyScribe

PennyScribe is a native macOS app that records microphone audio plus Mac system audio, or imports an existing audio/video file, then transcribes with `gpt-4o-transcribe-diarize` and creates a detailed meeting summary using one of:

- GPT-5.4-mini
- GPT-5.4
- GPT-5.5

The name is a nod to cheap BackgroundL/API usage: pennies for transcripts and summaries.

## Install

Open `dist/PennyScribe-macOS.dmg`, drag `PennyScribe.app` to Applications, then launch it.

The current DMG is Developer ID signed, notarized, and stapled.

## First run permissions

macOS will ask for:

- Microphone: needed to record your own voice.
- Screen & System Audio Recording: needed for system audio, such as audio from Zoom.

If recording fails the first time, open System Settings → Privacy & Security and enable those permissions for PennyScribe, then restart the app.

## API keys

The app can store multiple OpenAI API keys. Key labels are stored in app preferences; the key secrets are stored in macOS Keychain. Select the key you want before transcription/summarization.

## Recording or uploading media

Use either:

- Start Recording / Stop to capture mic + Mac system audio.
- Choose Audio/Video to import an existing media file, such as `.m4a`, `.mp3`, `.wav`, `.mp4`, `.mov`, or `.webm`.

Imported media is copied into a timestamped PennyScribe session folder before transcription so the transcript, summary, and source file stay together.

## Build locally

```bash
swift test
python3 scripts/build_macos_app.py --sign-identity '[REDACTED]'
xcrun notarytool submit dist/PennyScribe-macOS.dmg --keychain-profile [REDACTED] --wait
xcrun stapler staple dist/PennyScribe-macOS.dmg
```

## Notes

- Audio and imported media are stored locally first under `~/Documents/PennyScribe Recordings/`.
- Each meeting folder and generated file is timestamped, e.g. `PennyScribe-2026-04-30-013000-mixed.m4a`.
- Completed transcripts and summaries are saved next to the mixed audio/imported source as timestamped `.txt` and `.md` files and can be reloaded from the Past Meetings section in the app sidebar.
- Transcription and summarization send the selected audio/video or mixed recording/transcript to OpenAI using the selected API key.
- The app sends `gpt-4o-transcribe-diarize` with `chunking_strategy=auto` to the OpenAI audio transcription endpoint and sends the selected GPT model ID to the Responses API.
