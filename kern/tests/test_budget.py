import atexit as _atexit, os as _os, shutil as _shutil, tempfile as _tempfile
if not _os.path.basename(_tempfile.gettempdir()).startswith("nova-testlauf-"):   # ein Ordner je Testlauf, am Ende weg: nichts bleibt in /tmp liegen
    _tempfile.tempdir = _tempfile.mkdtemp(prefix="nova-testlauf-")
    _atexit.register(_shutil.rmtree, _tempfile.tempdir, ignore_errors=True)
import sys, tempfile, unittest
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from budget import Budget  # noqa: E402

T = datetime(2026, 12, 3, 12, 0)


class BudgetTest(unittest.TestCase):
    def neu(self, **mehr):
        mehr.setdefault("zugang_vorhanden", True)
        return Budget(Path(tempfile.mkdtemp()) / "kosten.json", **mehr)

    def test_ohne_zugang_nie(self):
        self.assertFalse(self.neu(zugang_vorhanden=False).reserviere(0.0001, T))

    def test_grenze_ist_hart(self):
        b = self.neu()
        self.assertTrue(b.reserviere(79.99, T))
        self.assertFalse(b.reserviere(0.02, T))
        self.assertTrue(b.reserviere(0.01, T))

    def test_gesamtgrenze_ist_hart(self):
        b = self.neu(grenze=1000, gesamt=1.0)
        self.assertFalse(b.reserviere(1.01, T))
        self.assertFalse(b.reserviere(1.01, T, pruefung=True))

    def test_unsinnige_schaetzung(self):
        for s in (0, -1, None, "viel", float("nan")):
            self.assertFalse(self.neu().reserviere(s, T))

    def test_abrechnen_und_behalten(self):
        b = self.neu()
        b.reserviere(2.0, T); b.rechne_ab(2.0, 1.5)
        self.assertEqual(Budget(b.datei).stand(T)["monat_eur"], 1.5)
        b.reserviere(1.0, T); b.rechne_ab(1.0, None)            # unbekannt: Schätzung bleibt
        self.assertEqual(b.stand(T)["monat_eur"], 2.5)

    def test_kaputter_zaehler_heisst_aus(self):
        d = Path(tempfile.mkdtemp()) / "kosten.json"; d.write_text("{halb")
        self.assertFalse(Budget(d, zugang_vorhanden=True).reserviere(0.001, T))
        for unsinn in ("[]", '{"verbraucht": null}', "7"):
            d.write_text(unsinn)
            self.assertFalse(Budget(d, zugang_vorhanden=True).reserviere(0.001, T), unsinn)

    def test_ablauf_pause_und_neuer_zeitraum(self):
        b = self.neu()
        b.reserviere(50, T)
        self.assertFalse(b.reserviere(0.001, datetime(2026, 12, 24, 15, 41)))
        self.assertFalse(b.pruefung_faellig(datetime(2026, 12, 24, 23, 0)))
        spaeter = datetime(2026, 12, 25, 0, 5)
        self.assertTrue(b.pruefung_faellig(spaeter))
        b.merke_pruefung(spaeter)
        self.assertFalse(b.pruefung_faellig(datetime(2026, 12, 25, 3, 0)))
        self.assertTrue(b.pruefung_faellig(datetime(2026, 12, 25, 6, 5)))
        b.neuer_zeitraum(spaeter, 0.0001)
        self.assertTrue(b.reserviere(0.001, spaeter))
        self.assertEqual(b.stand(spaeter)["ablauf"], "2027-01-24T15:41:00")

    def test_warnung_einmal(self):
        b = self.neu()
        b.reserviere(39.9, T); self.assertIsNone(b.warnung_faellig())
        b.reserviere(0.2, T); self.assertEqual(b.warnung_faellig(), "api_warnung"); self.assertEqual(b.warnung_faellig(), "api_warnung")
        b.warnung_gesendet(); self.assertIsNone(b.warnung_faellig())

    def test_ablehnung_pausiert(self):
        b = self.neu()
        b.pausiere("kein Guthaben", T)
        self.assertFalse(b.reserviere(0.001, T))
        self.assertTrue(b.reserviere(0.001, datetime(2026, 12, 3, 18, 1)))


if __name__ == "__main__":
    unittest.main()
