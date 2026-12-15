# Annotation Translation Engine

Live captions for one application's audio on macOS Tahoe 26. Requires Python 3, Apple Command Line Tools and a Mac that supports Apple's SpeechTranscriber. Run from the repository directory.

```sh
python3 main.py
```

Keep Terminal open. Python builds the Swift overlay and feeds it a scripted bilingual demo while idle.

## Live translation

Download English and Spanish in **System Settings → General → Language & Region → Translation Languages**. These offline translation packs are separate from speech recognition models. If translation fails, the original captions remain available.

1. Play a non-sensitive spoken clip in a dedicated application. The picker selects an entire application, potentially including other tabs.
2. Open **EN ⇄ ES** in the menu bar and leave **Auto** selected or lock the source to English (US) or Spanish (Mexico).
3. Choose **Choose app for audio…** and select the playback application. Allow macOS capture access if prompted. The first use of each language may require an internet connection for Apple's speech model download. Start playback again once the overlay says **Listening…**.
4. Read the original on the left and its translation on the right. A dot sequence indicates a pending translation. Partial captions can change as speech continues. If the meter stays quiet, verify playback and the selected app.
5. Use **● AUDIO → Stop audio** to clear captions and return to the ready screen. Stop before changing language. Hiding the window keeps capture running.

Auto mode runs two speech analyzers and compares confidence for overlapping segments. It can pick the wrong language or lose words when segments differ, particularly for brief replies, mixed speech or overlapping voices. Manual mode uses one analyzer. Apple Translation translates each selected phrase locally into the opposite language. Verify names, numbers and meaning against the speaker. Only use authorized audio.

## Reviewing a call

Expanded mode keeps the active call in memory with elapsed timestamps, original text and translation. Scroll upward to pause following. The bottom strip continues showing live speech. Click a row to select it, then click ★ Bookmark. Use Next bookmark in the menu to cycle through saved lines. Search either column and press Enter repeatedly to cycle through matches. Click Live to catch up.

Yellow highlights flag possible names, addresses, dates, numbers and numeric doses. These are approximate. Check details against the speaker.

Click a row to focus the overlay before using Option shortcuts. Up and Down step through phrases, Space toggles follow, L returns to live, B bookmarks, F searches and Delete ends and clears the call. While editing the search field, click a row to resume shortcuts. Menu commands also work in click-through mode.

**Reset call — stop and clear** sits directly below the audio selector. It stops capture and clears the entire active history, bookmarks, search and pending translations. Stop audio has the same effect. Select the audio source again for the next call. If stopping fails, quit the overlay.

## Controls and privacy

Drag the live strip or panel background. Toggle click-through to interact with windows underneath. Cycle the background between 52%, 25% and 85% opacity. Text stays opaque. The menu also offers compact mode, recenter, hide and quit.

ScreenCaptureKit supplies application audio with microphone capture disabled. Swift converts PCM to the speech model format and streams it to the on-device SpeechAnalyzer. The app does not write audio or captions to disk or send them to Python or a cloud transcription service.

Run `python3 -m unittest` to check demo and active call history. Test live mode with recorded speech in both languages, checking partial updates, long sentences, stopping and restarting with a clean transcript.
