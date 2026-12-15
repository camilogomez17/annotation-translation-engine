# Annotation Translation Engine

Live captions for one application's audio on macOS Tahoe 26. Requires Python 3, Apple Command Line Tools and a Mac that supports Apple's SpeechTranscriber. Run from the repository directory.

```sh
python3 main.py
```

Keep Terminal open. Python builds the Swift overlay and feeds it a scripted bilingual demo while idle.

## Live transcript

1. Play a non-sensitive spoken clip in a dedicated application. The picker selects an entire application, potentially including other tabs.
2. Open **EN ⇄ ES** in the menu bar and select **English** (US) or **Español** (Mexico).
3. Choose **Choose app for audio…** and select the playback application. Allow macOS capture access if prompted. The first use of each language may require an internet connection for Apple's speech model download. Start playback again once the overlay says **Listening…**.
4. Watch the level indicator and rolling transcript. Partial captions can change as speech continues. If the meter stays quiet, verify playback and the selected app.
5. Use **● AUDIO → Stop audio** to clear captions and return to the demo. Stop before changing language. Hiding the window keeps capture running.

Live mode transcribes one language at a time. Translation is only demonstrated by scripted examples. Verify names, numbers and meaning against the speaker. Only use authorized audio.

## Controls and privacy

Drag anywhere on the panel. Toggle click-through to interact with windows underneath. Cycle the background between 52%, 25% and 85% opacity. Text stays opaque. The menu also offers compact mode, recenter, hide and quit.

ScreenCaptureKit supplies application audio with microphone capture disabled. Swift converts PCM to the speech model format and streams it to the on-device SpeechAnalyzer. The app does not write audio or captions to disk or send them to Python or a cloud transcription service.

Run `python3 -m unittest` to check the Python demo history. Test live mode with recorded speech in both languages, checking partial updates, long sentences, stopping and restarting with a clean transcript.
