import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kern import AntwortAbgelehnt, fragen_id, pruefe_antwort  # noqa: E402

AID = "0123456789"
FRAGE = "Drei Angebote gefunden. Darf es bis 600 € kosten?"
OFFEN = [{"id": AID, "pid": "auto", "status": "wartet", "frage": {"text": FRAGE, "optionen": ["Ja", "Nein"]}}]


def antwort(**anders):
    a = {"pid": "auto", "aid": AID, "frage_id": fragen_id(AID, FRAGE), "text": "Ja, bis 600 €"}
    a.update(anders)
    return {k: v for k, v in a.items() if v is not ...}


class AntwortTest(unittest.TestCase):
    def test_passende_antwort_geht(self):
        self.assertEqual(pruefe_antwort(antwort(), OFFEN, set()), {"pid": "auto", "text": "Ja, bis 600 €"})

    def test_fragen_id_fester_wert(self):
        # Derselbe Wert steht als Prüfwert in der App (Meldungen.swift): beide Seiten müssen gleich rechnen
        self.assertEqual(fragen_id("0123456789", "Darf ich buchen?"), "66f1b44bf80ed180")
        self.assertEqual(len(fragen_id(AID, FRAGE)), 16)
        self.assertEqual(fragen_id(AID, "x" * 400), fragen_id(AID, "x" * 300))      # Mitteilungen kürzen auf 300 Zeichen
        self.assertNotEqual(fragen_id(AID, FRAGE), fragen_id("9876543210", FRAGE))

    def test_fehlende_felder_abgelehnt(self):
        for feld in ("pid", "aid", "frage_id", "text"):
            for wert in (..., "", None, 7):
                with self.subTest(feld=feld, wert=wert):
                    with self.assertRaises(AntwortAbgelehnt):
                        pruefe_antwort(antwort(**{feld: wert}), OFFEN, set())

    def test_frage_nicht_mehr_offen(self):
        for status in ("laeuft", "beantwortet", "erledigt", "fehler"):
            with self.assertRaises(AntwortAbgelehnt):
                pruefe_antwort(antwort(), [dict(OFFEN[0], status=status)], set())
        with self.assertRaises(AntwortAbgelehnt):
            pruefe_antwort(antwort(), [], set())                                    # Auftrag unbekannt
        with self.assertRaises(AntwortAbgelehnt):
            pruefe_antwort(antwort(), [dict(OFFEN[0], frage=None)], set())

    def test_antwort_auf_andere_frage(self):
        with self.assertRaises(AntwortAbgelehnt):                                   # alte Meldung, inzwischen neue Frage im selben Auftrag
            pruefe_antwort(antwort(), [dict(OFFEN[0], frage={"text": "Soll ich wirklich löschen?"})], set())
        with self.assertRaises(AntwortAbgelehnt):                                   # falsches Projekt
            pruefe_antwort(antwort(pid="reise"), OFFEN, set())
        with self.assertRaises(AntwortAbgelehnt):                                   # Frage eines anderen Auftrags
            pruefe_antwort(antwort(frage_id=fragen_id("aaaaaaaaaa", FRAGE)), OFFEN, set())

    def test_nur_einmal(self):
        erledigt = {fragen_id(AID, FRAGE)}
        with self.assertRaises(AntwortAbgelehnt):
            pruefe_antwort(antwort(), OFFEN, erledigt)


if __name__ == "__main__":
    unittest.main()
