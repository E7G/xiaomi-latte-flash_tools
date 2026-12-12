#!/usr/bin/env python3
"""Host-only failures for the opt-in Mi Pad 2 audio check. No device access."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import mipad2_audio_idle as probe


class AudioTest(unittest.TestCase):
    def test_selectors(self):
        for wrong in range(5):
            with self.subTest(wrong=wrong):
                values = ["0", "1", "off", "off"]
                if wrong < len(values):
                    values[wrong] = ["1", "0", "on", "on"][wrong]
                with patch.object(probe, "read", side_effect=[": values=" + v for v in values]):
                    if wrong < len(values):
                        with self.assertRaises(RuntimeError):
                            probe.selectors()
                    else:
                        probe.selectors()

    def test_power(self):
        for active in (True, False):
            lines = [Path(node).name + ": " + ("On" if active else "Off") + "  in 0 out 1"
                     for node in probe.NODES]
            lines.extend(Path(n).name + ": Off" for n in probe.UNUSED)

            def sample(rows):
                files = ["state: RUNNING" if active else "closed", "closed", "closed",
                         "active" if active else "suspended"]
                with patch.object(Path, "read_text", side_effect=files), \
                     patch.object(probe, "read", return_value="\n".join(rows)):
                    return probe.sample()

            expected = probe.ACTIVE if active else probe.IDLE
            self.assertEqual(sample(lines), expected)
            for index in range(len(lines)):
                with self.subTest(active=active, node=index):
                    bad = lines.copy()
                    name, state = bad[index].split(": ")
                    bad[index] = name + (": Off" if state.startswith("On") else ": On")
                    if index < len(probe.NODES):
                        self.assertNotEqual(sample(bad), expected)
                    else:
                        with self.assertRaises(RuntimeError):
                            sample(bad)
            for malformed in (lines[:-1], lines[::-1], ["PLL: unavailable"] + lines[1:]):
                with self.assertRaises(RuntimeError):
                    sample(malformed)


if __name__ == "__main__":
    unittest.main()
