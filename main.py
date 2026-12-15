"""Play a bilingual demo through the native Mac overlay."""
import json
import os
import subprocess
from collections import deque
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DEMO = [
    ("Good morning. How can I help?", "Buenos días. ¿En qué puedo ayudarle?"),
    ("Quiero cambiar mi cita.", "I'd like to reschedule my appointment."),
    ("Would Friday morning work?", "¿Le viene bien el viernes por la mañana?"),
    ("Sí, después de las diez.", "Yes, after ten."),
    ("How about eleven thirty?", "¿Qué tal a las once y media?"),
    ("Perfecto, muchas gracias.", "Perfect, thank you very much."),
]


class Conversation:
    def __init__(self):
        self.history = deque(maxlen=3)

    def add(self, original, translation):
        self.history.append({"original": original, "translation": translation})
        return json.dumps(list(self.history), ensure_ascii=False)


def main():
    executable = ROOT / "HUD"
    source = ROOT / "Overlay.swift"
    if (not os.access(executable, os.X_OK)
            or executable.stat().st_mtime_ns <= source.stat().st_mtime_ns):
        subprocess.run(["/usr/bin/swiftc", str(source), "-o", str(executable)], check=True)
    with subprocess.Popen([str(executable)], stdin=subprocess.PIPE,
                          encoding="utf-8") as panel:
        try:
            while panel.poll() is None:
                conversation = Conversation()
                for original, translation in DEMO:
                    print(conversation.add(original, translation),
                          file=panel.stdin, flush=True)
                    try:
                        return panel.wait(timeout=4)
                    except subprocess.TimeoutExpired:
                        pass
        except (KeyboardInterrupt, BrokenPipeError):
            if panel.poll() is None:
                panel.terminate()


if __name__ == "__main__":
    main()
