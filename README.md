# MeetingScribe

MeetingScribe is a native macOS app that records both microphone audio and Mac system audio, mixes them into a single audio file, transcribes with `gpt-4o-transcribe-diarize`, and creates a detailed meeting summary using one of:

- GPT-5.4-mini
- GPT-5.4
- GPT-5.5

## Install

Open `dist/MeetingScribe-macOS.dmg`, drag `MeetingScribe.app` to Applications, then launch it.

The current DMG is Developer ID signed, notarized, and stapled.

## First run permissions

macOS will ask for:

- Microphone: needed to record your own voice.
- Screen & System Audio Recording: needed for system audio, such as audio from Zoom.

If recording fails the first time, open System Settings → Privacy & Security and enable those permissions for MeetingScribe, then restart the app.

## API keys

The app can store multiple OpenAI API keys. Key labels are stored in app preferences; the key secrets are stored in macOS Keychain. Select the key you want before transcription/summarization.

## Build locally

```bash
swift test
python3 scripts/build_macos_app.py --sign-identity '[REDACTED]'
xcrun notarytool submit dist/MeetingScribe-macOS.dmg --keychain-profile [REDACTED] --wait
xcrun stapler staple dist/MeetingScribe-macOS.dmg
```

## Notes

- Audio is recorded locally first under `~/Documents/MeetingScribe Recordings/`.
- Each meeting folder and generated file is timestamped, e.g. `MeetingScribe-2026-04-30-013000-mixed.m4a`.
- Completed transcripts and summaries are saved next to the mixed audio as timestamped `.txt` and `.md` files and can be reloaded from the Past Meetings section in the app sidebar.
- Transcription and summarization send the mixed audio/transcript to OpenAI using the selected API key.
- The app sends `gpt-4o-transcribe-diarize` with `chunking_strategy=auto` to the OpenAI audio transcription endpoint and sends the selected GPT model ID to the Responses API.
