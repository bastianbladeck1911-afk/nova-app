import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kern import AntwortAbgelehnt, fragen_id, zonen, lies_auftraege, pruefe_antwort  # noqa: E402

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

    def test_mehrere_wartende_im_selben_projekt(self):
        zweite = {"id": "aaaaaaaaaa", "pid": "auto", "status": "wartet", "frage": {"text": "Und der Termin?"}}
        with self.assertRaises(AntwortAbgelehnt):
            pruefe_antwort(antwort(), OFFEN + [zweite], set())
        andere = dict(zweite, pid="reise")                                          # wartet in einem anderen Projekt: stört nicht
        self.assertEqual(pruefe_antwort(antwort(), OFFEN + [andere], set())["pid"], "auto")
        fertig = dict(zweite, status="erledigt")
        self.assertEqual(pruefe_antwort(antwort(), OFFEN + [fertig], set())["pid"], "auto")

    def test_nur_einmal(self):
        erledigt = {fragen_id(AID, FRAGE)}
        with self.assertRaises(AntwortAbgelehnt):
            pruefe_antwort(antwort(), OFFEN, erledigt)


class Lichtgruppen(unittest.TestCase):
    MITGLIEDER = {
        "light.essen": ["light.essen_o", "light.essen_u"],                 # Raumgruppe, ihre Lampen stehen sonst nirgends
        "light.wohnung": ["light.decke", "light.essen", "light.sofa_l"],   # Zone über alles
        "gruppe.sofa": ["light.sofa_l", "light.sofa_r"],
        "light.flur": ["light.flur_1", "light.decke"],                     # überschneidet sich mit einer Einzellampe
    }

    def test_zone_entfaellt_raumgruppe_bleibt(self):
        kacheln = ["light.decke", "light.essen", "gruppe.sofa", "light.wohnung", "light.flur", "media_player.tv"]
        self.assertEqual(zonen(kacheln, self.MITGLIEDER), {"light.wohnung", "light.flur"})

    def test_ohne_gruppen_entfaellt_nichts(self):
        self.assertEqual(zonen(["light.a", "light.b"], {}), set())


class AuftraegeLesen(unittest.TestCase):
    def test_fehler_wird_ausdruecklich_gemeldet(self):
        def kaputt():
            raise OSError("keine Verbindung")
        for hole in (kaputt, lambda: (502, None), lambda: (200, None), lambda: (200, {"auftraege": None}), lambda: (200, [])):
            liste, fehler = lies_auftraege(hole)
            self.assertEqual(liste, [])
            self.assertTrue(fehler)

    def test_leer_ohne_fehler_heisst_nichts_offen(self):
        self.assertEqual(lies_auftraege(lambda: (200, {"auftraege": []})), ([], None))

    def test_liste_kommt_durch(self):
        liste, fehler = lies_auftraege(lambda: (200, {"auftraege": [dict(OFFEN[0])]}))
        self.assertIsNone(fehler)
        self.assertEqual(liste[0]["id"], AID)


if __name__ == "__main__":
    unittest.main()
