# Voice assistance for parents and school communication

## What is included

The Android app provides optional short-form voice dictation and read-aloud controls in the parent contact screen, school contact inbox, announcements, homework feed and parent dashboard fee/result/attendance information.

- Parents can choose English or Twi before dictating a message.
- Recognized words are inserted into the normal text field. The parent can correct the words and must tap **Send to school** to submit the text.
- School staff can dictate a reply and review it before sending.
- Announcement, homework, message text and parent fee/result/attendance details can be read aloud in English or Twi when the parent taps the relevant speaker control.
- Parent read-aloud is never started automatically. Fee balances, marks, comments and attendance may be audible to people nearby, so the parent dashboard reminds users to listen where others cannot overhear private school information.
- The app checks the speech and text-to-speech languages actually exposed by the phone. It does not claim Twi works when the phone does not expose an Akan/Twi locale or voice.
- A microphone is opened only after the user taps the microphone button. There is no always-listening microphone or wake word.

## Important distinction: dictation is not an audio message

This implementation sends the recognized text through the existing authenticated contact-request API. It does **not** record, upload or store audio files, and the school inbox receives the resulting text, not a playable voice note.

The Android speech service may use an on-device recognizer or a network-backed recognizer depending on the phone's installed speech service and its settings. The app itself does not upload raw recordings to the school backend. Parents should review the transcript carefully before sending, especially names, dates, money amounts and student details. Read-aloud speaks only the verified child's information already visible on the parent dashboard, and only after the parent taps the speaker; avoid using it in a public or shared space.

Actual recorded voice-note sending and playback would require an approved audio-storage provider, upload/download API, access rules, retention/deletion policy and school consent. Those are intentionally not added by this feature.

## Phone language availability

Speech-to-text uses language packs exposed by the Android speech recognizer. Text-to-speech uses voices exposed by the Android TTS engine. Availability differs by phone, Android version, installed Google/Android services and downloaded language packs.

English uses the phone's installed English locale, preferring Ghanaian English when available. Twi looks for an exposed Akan/Twi locale such as `ak-GH` or `ak`. When Twi is unavailable, the app asks the user to choose English or type instead of silently interpreting Twi as English.

The recognizer is designed for short phrases and dictation, not continuous listening. Short pauses can end a listening session; the user can tap the microphone again to continue.

## Android permissions

The generated Android manifest is updated by `mobile/scripts/configure_android_voice_permissions.py`. It adds microphone access and Android 11+ service visibility for speech recognition and text-to-speech. Android still asks the user to grant microphone access when speech dictation is first used.

The helper is idempotent and its unit tests run in CI. The speech and TTS packages are selected to fit the project's existing Dart SDK lower bound; do not upgrade them to a release that requires a newer Dart/Flutter SDK without updating and validating the project's toolchain.
