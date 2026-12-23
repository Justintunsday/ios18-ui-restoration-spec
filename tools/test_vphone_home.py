import unittest
from unittest.mock import patch
from vphone_home import home_swipe, is_home_swipe


class BottomEdge(unittest.TestCase):
    def test_routing(self):
        self.assertTrue(is_home_swipe(196, 848, 196, 440))
        self.assertFalse(is_home_swipe(196, 400, 196, 120))
        self.assertFalse(is_home_swipe(350, 848, 40, 770))

    @patch("vphone_home.time.sleep")
    def test_sequence(self, _):
        events = []
        home_swipe(rpc=lambda name, params: events.append(params))
        self.assertEqual([e["phase"] for e in events], ["down"] + ["move"] * 12 + ["up"])
        self.assertTrue(all(e["edge"] == 2 and e["normalized"] for e in events))
        self.assertAlmostEqual(events[-1]["y"], 450 / 852)

    @patch("vphone_home.time.sleep")
    def test_release_on_failure(self, _):
        phases = []

        def rpc(name, params):
            phases.append(params["phase"])
            if phases[-1] == "move":
                raise OSError("dropped move")

        with self.assertRaises(OSError):
            home_swipe(rpc=rpc)
        self.assertEqual(phases, ["down", "move", "up"])


if __name__ == "__main__":
    unittest.main()
