# Annotation Translation Engine

Run `python3 main.py` on macOS Tahoe with Python 3 and Apple Command Line Tools. Keep Terminal open while using the menu bar panel. The first build may take a minute.

### Position and contrast

Drag anywhere on the panel, including the text. Use **EN ⇄ ES → Toggle click-through** to pass clicks to the browser. Toggle again to move the panel. **Cycle background opacity** changes the backing from 52% to 25%, then 85% and back. Text stays opaque. The menu also offers compact mode, recenter, hide and quit.

### Test app audio

1. Start a non-sensitive audio clip in a dedicated app. The selection covers an entire application, potentially including other tabs.
2. Select **EN ⇄ ES → Choose app for audio…** and select that app in the macOS picker. macOS may request screen and system audio access.
3. Look for **● AUDIO** and a moving level meter. Pause playback to check for silence. The scripted demo is suspended during capture. There is no live transcription or translation yet.
4. Use **● AUDIO → Stop audio** to return to demo mode. Hiding the panel does not stop capture. Quit ends the process.

ScreenCaptureKit supplies application audio. The program registers only an audio output, disables microphone capture, computes peak levels in memory and does not save or transmit audio. No virtual driver is needed. Use approved sources only.

Run `python3 -m unittest` to check Python rolling history and session isolation. The native picker, drag behavior and audio levels require an interactive Mac session to verify.
