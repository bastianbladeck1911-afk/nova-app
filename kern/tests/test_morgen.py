import sys, unittest
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import morgen  # noqa: E402

J = datetime(2026, 12, 4, 6, 30)


class Morgen(unittest.TestCase):
    def test_ruf(self):
        for t in ("Guten Morgen", "guten morgen, Nova!", "Moin", "Morgenüberblick"):
            self.assertTrue(morgen.ist_ruf(t), t)
        for t in ("Morgen um 7 Licht an", "Guten Morgen, mach das Licht an", "morgen"):
            self.assertFalse(morgen.ist_ruf(t), t)

    def test_ohne_kalender_nichts_behaupten(self):
        t = morgen.ueberblick({}, [], [], J)
        self.assertIn("Kalender sehe ich gerade nicht", t)
        self.assertNotIn("Keine Termine", t)
        self.assertIn("Kalender sehe ich gerade nicht", morgen.ueberblick({"kalender_zeit": "2026-12-01T08:00:00"}, [], [], J))

    def test_voll(self):
        t = morgen.ueberblick({"kalender_zeit": "2026-12-04T06:00:00", "erinnerungen_zeit": "2026-12-03T22:00:00",
                               "alle_termine": [{"beginn": "2026-12-04T09:00:00+01:00", "titel": "Zahnarzt"}, {"beginn": "2026-12-05T09:00:00+01:00", "titel": "Später"}],
                               "erinnerungen": [{"titel": "Müll", "faellig": "2026-12-04"}]},
                              [{"name": "Wohnen", "geraete": [{"art": "light", "an": True}]}], [], J)
        for teil in ("• 09:00 Zahnarzt", "• Müll", "brennt noch Licht: Wohnen."):
            self.assertIn(teil, t)
        self.assertNotIn("Später", t)


if __name__ == "__main__":
    unittest.main()
