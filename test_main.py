import json
import unittest
from main import Conversation, DEMO


class ConversationTests(unittest.TestCase):
    def test_recent_pairs_stay_aligned(self):
        history = Conversation()
        for pair in DEMO:
            rows = json.loads(history.add(*pair))
        self.assertEqual([(r["original"], r["translation"]) for r in rows], DEMO[-3:])

    def test_sessions_are_independent(self):
        first = Conversation()
        first.add(*DEMO[0])
        self.assertEqual(len(json.loads(Conversation().add(*DEMO[1]))), 1)
