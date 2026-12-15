# Annotation Translation Engine

A macOS overlay prototype for practicing English and Spanish interpretation.
The Python driver cycles through six scripted pairs every four seconds. It never listens to calls, reads the browser, or generates translations.

On macOS Tahoe with Python 3 and Apple Command Line Tools installed, run this from the project directory.

```sh
python3 main.py
```

Keep Terminal open. The first launch may take a minute to compile the Swift panel.
Use **EN ⇄ ES** in the menu bar to hide the panel, switch between one and three rows, change opacity, recenter, or quit. Unlock it to drag the background, then lock it to pass clicks through to the browser.

Run `python3 -m unittest` to check the rolling history and session isolation.
The Python Conversation class sends each snapshot as one JSON line to the Swift panel through standard input.
