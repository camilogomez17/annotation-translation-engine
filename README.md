# Annotation Translation Engine

Live captions for one application's audio on macOS Tahoe 26. Requires Python 3, Apple Command Line Tools and a Mac that supports Apple's SpeechTranscriber. Run from the repository directory.

```sh
python3 main.py
```

Keep Terminal open. Python builds the Swift overlay when missing or outdated and feeds it a scripted bilingual demo while idle.

## Live translation

Download English and Spanish in **System Settings → General → Language & Region → Translation Languages**. These offline translation packs are separate from speech recognition models. If translation fails, the original captions remain available.

1. Play a non-sensitive spoken clip in a dedicated application. The picker selects an entire application, potentially including other tabs.
2. Open **EN ⇄ ES** in the menu bar and leave **Auto** selected or lock the source to English (US) or Spanish (Mexico).
3. Choose **Choose app for audio…** and select the playback application. Allow macOS capture access if prompted. The first use of each language may require an internet connection for Apple's speech model download. Start playback again once the overlay says **Listening…**.
4. Read the original on the left and its translation on the right. A dot sequence indicates a pending translation. Partial captions can change as speech continues. If the meter stays quiet, verify playback and the selected app.
5. Use **● AUDIO → Stop audio** to clear captions and return to the ready screen. Stop before changing language. Hiding the window keeps capture running.

Auto mode runs two speech analyzers and compares confidence for overlapping segments. It can pick the wrong language or lose words when segments differ, particularly for brief replies, mixed speech or overlapping voices. Manual mode uses one analyzer. Apple Translation translates each selected phrase locally into the opposite language. Verify names, numbers and meaning against the speaker. Only use authorized audio.

## Resizing the overlay

Turn off click-through and drag an edge or corner. Drag the top or bottom edge to change height, either side to change width, or any corner to change both. Extra height shows more history in expanded calls and more caption lines in compact calls. The overlay remembers the width and separate heights for expanded calls, the compact/ready strip and the expanded demo until quit.

## Medication translation

After Apple Translation, the local glossary normalizes 18 generic names in English and Spanish, including paracetamol as an alias for acetaminophen. It matches whole words and ignores case and accents. If the recognized medications or their occurrence counts differ, the app keeps Apple's wording and flags **medication**. It cannot verify a dose, identify an unknown drug or correct a misheard name. Confirm medications with the speaker.

## Reviewing translation warnings

Orange **Check** labels appear in the live header and remain on history rows. Choose **Next phrase to check** in the menu bar to cycle through flagged rows. The latest draft can change as speech continues.

- **Numbers** compares written digits in sequence, including repeated values. **Units** checks recognized units attached to digits, including common English and Spanish dosage and time units.
- **Negation** means only one side contains a recognized negative expression.
- **Translation unavailable** means the translation failed, was empty or was interrupted.

The number, unit and negation checks leave the text unchanged. They can miss spoken number words, negation scope, unit conversions and mistakes present on both sides. Reordered dates and different number formatting can trigger false alarms. Compare with the speaker and ask for clarification when necessary. An unflagged line can still be wrong.

## Reviewing a call

Expanded mode keeps the active call in memory with elapsed timestamps, original text and translation. Scroll upward to pause following. The bottom strip continues showing live speech. Click a row to select it, then click ★ Bookmark. Use Next bookmark in the menu to cycle through saved lines. Search either column and press Enter repeatedly to cycle through matches. Click Live to catch up.

Yellow highlights flag possible names, addresses, dates, numbers and numeric doses. These are approximate. Check details against the speaker.

Click a row to focus the overlay before using Option shortcuts. Up and Down step through phrases, Space toggles follow, L returns to live, B bookmarks, F searches and Delete ends and clears the call. While editing the search field, click a row to resume shortcuts. Menu commands also work in click-through mode.

**Reset call — stop and clear** sits directly below the audio selector. It stops capture and clears the entire active history, bookmarks, search and pending translations. Stop audio has the same effect. Select the audio source again for the next call. Reset discards the local history before macOS confirms the stop. If macOS reports a stop failure, use Retry stop or quit immediately. The overlay blocks new capture while waiting for confirmation.

## Interruptions and timing

If recognition or capture fails, existing captions remain in memory for review. Choose **Resume same call…** and reselect the source to continue. Timestamps resume at the last recognized endpoint, excluding the interruption. Speech during the gap cannot be restored. Use **Reset call** before switching calls. Quitting loses history.

Auto compares confidence only for closely aligned competing speech spans. Short responses require a larger confidence difference to switch language. A shorter result nested in a finalized sentence cannot erase it. Revisions of final wording appear as **Earlier** in the original column and remain searchable. Drafts can still change. Differently segmented speech may produce duplicate lines.

The history pane uses a moving window of up to 32 rows. The entire active call remains searchable. Speech lag estimates the gap between the latest sampled audio position and the speech result endpoint. Last translation measures the latest successful translation request. Both values exclude some pipeline delays. Neither measures end-to-end latency.

## Controls and privacy

Drag the live strip or panel background. Toggle click-through to interact with windows underneath. Cycle the background between 52%, 25% and 85% opacity. Text stays opaque. The menu also offers compact mode, recenter, hide and quit.

ScreenCaptureKit supplies application audio with microphone capture disabled. Swift converts PCM to the speech model format and streams it to the on-device SpeechAnalyzer. The app does not write audio or captions to disk or send them to Python or a cloud transcription service.

Run `python3 -m unittest` to check demo and active call history. Test live mode with recorded speech in both languages, checking partial updates, long sentences, stopping and restarting with a clean transcript.
