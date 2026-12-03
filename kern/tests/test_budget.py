import sys, tempfile, unittest
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from budget import Budget  # noqa: E402


class BudgetTest(unittest.TestCase):
    def neu(self, **mehr):
        return Budget(Path(tempfile.mkdtemp()) / "kosten.json", **mehr)

    def test_ohne_zugang_nie(self):
        self.assertFalse(self.neu().darf(0.0001))

    def test_monatsgrenze_ist_hart(self):
        b = self.neu(zugang_vorhanden=True)
        dez = datetime(2026, 12, 3)
        b.buche(79.99, dez)
        self.assertTrue(b.darf(0.01, dez))
        self.assertFalse(b.darf(0.02, dez))
        self.assertTrue(b.darf(0.02, datetime(2027, 1, 1)))        # neuer Monat

    def test_gesamtgrenze_ist_hart(self):
        b = self.neu(zugang_vorhanden=True, monat=1000)
        b.buche(959.99)
        self.assertFalse(b.darf(0.02))

    def test_unsinnige_schaetzung(self):
        b = self.neu(zugang_vorhanden=True)
        for s in (0, -1, None, "viel"):
            self.assertFalse(b.darf(s))

    def test_bleibt_erhalten(self):
        b = self.neu(zugang_vorhanden=True)
        b.buche(1.5)
        self.assertEqual(Budget(b.datei, zugang_vorhanden=True).stand()["gesamt_eur"], 1.5)


if __name__ == "__main__":
    unittest.main()
