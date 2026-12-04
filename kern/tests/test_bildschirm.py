import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import bildschirm  # noqa: E402


class Ruf(unittest.TestCase):
    def test_oeffnen_und_schliessen(self):
        for t in ("Öffne meinen Trading bot auf meinem Mini PC", "Zeig mir das Trading Lab am Bildschirm", "Trading Lab auf dem Mini-PC öffnen"):
            self.assertEqual(bildschirm.ruf(t), "lab", t)
        self.assertEqual(bildschirm.ruf("Schließ das Trading Lab"), "auftraege")
        self.assertEqual(bildschirm.ruf("Öffne meinen Trading Bot"), "app")
        self.assertNotIn("Mini-PC", bildschirm.zeige(None, "app")["kurz"])

    def test_arbeit_bleibt_auftrag(self):
        for t in ("Baue meinen Trading Bot um und zeig mir das", "Wie läuft der Trading Bot", "Öffne die Website", "Prüf den Trading Bot und zeig die Fehler"):
            self.assertIsNone(bildschirm.ruf(t), t)

    def test_antwort(self):
        self.assertIn("offen", bildschirm.zeige(lambda *a, **k: (200, {}), "lab")["kurz"])
        self.assertIn("erreiche", bildschirm.zeige(lambda *a, **k: (500, {}), "lab")["kurz"])


if __name__ == "__main__":
    unittest.main()
