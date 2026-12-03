import sys, unittest
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from absicht import erkenne  # noqa: E402

MI = datetime(2026, 12, 2, 18, 0)        # Mittwoch
LAMPEN = ["Wohnen", "Sofa", "Küche", "Schlafen", "Essen", "Wohnwand"]

# (Eingabe, erwartete Art) – Messfragen, keine Gesprächsinhalte
SAETZE = [
    ("Fr 17 Uhr Pflanzen gießen", "erinnerung"),
    ("Fr 20 Uhr Fest", "termin"),
    ("Licht aus", "licht"),
    ("Mach das Licht im Wohnen an", "licht"),
    ("Sofa auf 40 Prozent", "licht"),
    ("Küche Licht heller", "licht"),
    ("alles aus", "licht"),
    ("Erinnere mich morgen um 8 an den Müll", "erinnerung"),
    ("erinner mich in 20 Minuten Wäsche aufhängen", "erinnerung"),
    ("Morgen 9 Uhr Zahnarzt", "termin"),
    ("Samstag 14 bis 16 Uhr Tauchen", "termin"),
    ("Donnerstag 19:30 Vorstandssitzung Verein", "termin"),
    ("Montag Rechnung überweisen", "erinnerung"),
    ("heute Abend Anna anrufen", "erinnerung"),
    ("12.12. 18 Uhr Weihnachtsfeier", "termin"),
    ("Wie entkalke ich die Kaffeemaschine?", "frage"),
    ("Was bedeutet die Fehlermeldung E4 an der Spülmaschine", "frage"),
    ("Such mir eine Zugverbindung nach Hamburg", "auftrag"),
    ("Vergleiche Winterreifen für mein Auto", "auftrag"),
    ("Sortiere die Steuerbelege", "auftrag"),
    ("Dienstag 10 Uhr Baustelle Nordstadt", "termin"),
    ("Freitag Paket abholen", "erinnerung"),
    ("um halb sechs Training", "termin"),
    ("übermorgen Wasserfilter bestellen", "erinnerung"),
    ("Schlafen aus", "licht"),
    ("Esszimmerlicht aus", "licht"),
    ("Esszimmer Licht aus", "licht"),
    ("Mach die Küchenlampe an", "licht"),
    ("Wohnzimmerlicht auf 30 Prozent", "licht"),
    ("Kannst du das Licht ausmachen?", "licht"),
]


class Absichten(unittest.TestCase):
    def test_saetze(self):
        falsch = [(s, e, erkenne(s, MI, LAMPEN).art) for s, e in SAETZE if erkenne(s, MI, LAMPEN).art != e]
        self.assertEqual(falsch, [], f"{len(falsch)} von {len(SAETZE)} falsch")

    def test_vision_beispiele(self):
        e = erkenne("Fr 17 Uhr Pflanzen gießen", MI)
        self.assertEqual((e.art, e.wann, e.titel), ("erinnerung", datetime(2026, 12, 4, 17, 0), "Pflanzen gießen"))
        t = erkenne("Fr 20 Uhr Fest", MI)
        self.assertEqual((t.art, t.wann, t.bis, t.titel), ("termin", datetime(2026, 12, 4, 20, 0), datetime(2026, 12, 4, 21, 0), "Fest"))
        self.assertEqual(e.kurz(), "Freitag 17 Uhr: Pflanzen gießen")

    def test_zeiten(self):
        self.assertEqual(erkenne("erinner mich in 20 Minuten Wäsche aufhängen", MI).wann, datetime(2026, 12, 2, 18, 20))
        self.assertEqual(erkenne("Morgen 9 Uhr Zahnarzt", MI).wann, datetime(2026, 12, 3, 9, 0))
        self.assertEqual(erkenne("12.12. 18 Uhr Weihnachtsfeier", MI).wann, datetime(2026, 12, 12, 18, 0))
        s = erkenne("Samstag 14 bis 16 Uhr Tauchen", MI)
        self.assertEqual((s.wann, s.bis), (datetime(2026, 12, 5, 14, 0), datetime(2026, 12, 5, 16, 0)))
        self.assertEqual(erkenne("um halb sechs Training", MI).wann, datetime(2026, 12, 3, 17, 30))
        self.assertEqual(erkenne("Donnerstag 19:30 Vorstandssitzung Verein", MI).wann, datetime(2026, 12, 3, 19, 30))
        # Uhrzeit heute schon vorbei → morgen
        self.assertEqual(erkenne("erinnere mich um 8 Uhr an den Müll", MI).wann, datetime(2026, 12, 3, 8, 0))

    def test_licht(self):
        self.assertEqual(erkenne("Licht aus", MI, LAMPEN).licht, {"aktion": "aus", "ziel": "alle"})
        self.assertEqual(erkenne("Mach das Licht im Wohnen an", MI, LAMPEN).licht, {"aktion": "an", "ziel": "Wohnen"})
        self.assertEqual(erkenne("Sofa auf 40 Prozent", MI, LAMPEN).licht, {"aktion": "hell", "ziel": "Sofa", "wert": 40})
        self.assertEqual(erkenne("Licht aus", MI, LAMPEN).kurz(), "Licht aus")

    def test_unklar_bleibt_unklar(self):
        for s in ("Hm", "Anna", "blau"):
            self.assertEqual(erkenne(s, MI, LAMPEN).art, "unklar", s)
        self.assertLess(erkenne("Freitag Anna", MI).sicher, 0.6)      # geht an Stufe 2

    def test_schnell(self):
        import time
        start = time.perf_counter()
        for _ in range(40):
            for s, _e in SAETZE:
                erkenne(s, MI, LAMPEN)
        je = (time.perf_counter() - start) / (40 * len(SAETZE)) * 1000
        print(f"\nMessung: {je:.3f} ms je Eingabe (Regeln, {40 * len(SAETZE)} Durchläufe)")
        self.assertLess(je, 5)



class Uhrzeitworte(unittest.TestCase):
    def test_um_mit_wort_oder_zahl(self):
        for satz, stunde, titel in [("Erinnere mich morgen um neun an Test Blumen", 9, "Test Blumen"),
                                    ("Erinnere mich morgen um drei an Test", 15, "Test"),
                                    ("Erinnere mich morgen um 9 an Test", 9, "Test"),
                                    ("Erinnere mich morgen um zehn Uhr an Test", 10, "Test")]:
            a = erkenne(satz, MI, LAMPEN)
            self.assertEqual((a.wann.hour, a.titel), (stunde, titel), satz)

    def test_tageszeit_entscheidet(self):
        for satz, stunde in [("Erinnere mich morgen um acht Uhr abends an Test", 20), ("Erinnere mich morgen um 8 Uhr abends an Test", 20),
                             ("Erinnere mich morgen um fünf Uhr morgens an Test", 5), ("Erinnere mich morgen um drei nachts an Test", 3),
                             ("Erinnere mich morgen um 9 Anna anzurufen", 9)]:
            self.assertEqual(erkenne(satz, MI, LAMPEN).wann.hour, stunde, satz)

    def test_personen_und_cent_sind_keine_uhrzeit(self):
        for satz in ("Erinnere mich morgen an das Meeting um 2 Personen zu laden", "Erinnere mich morgen den Preis um 20 Cent zu senken"):
            self.assertEqual(erkenne(satz, MI, LAMPEN).wann.hour, 9, satz)

    def test_mengen_sind_keine_uhrzeit(self):
        a = erkenne("Erinnere mich morgen an die Erhöhung um 5 Prozent", MI, LAMPEN)
        self.assertEqual(a.wann.hour, 9)
        self.assertIn("5 Prozent", a.titel)

    def test_endzeit_in_der_bestaetigung(self):
        a = erkenne("Dienstag von 15 bis 18:00 Uhr Test Training", MI, LAMPEN)
        self.assertEqual(a.kurz(), "Dienstag 15 bis 18 Uhr: Test Training")


class SchaltetNicht(unittest.TestCase):
    """Sätze, bei denen nie sofort Licht geschaltet werden darf (Funde der Gegenprüfung)."""
    def test_nicht(self):
        for s in ["Wie lange ist das Wohnzimmerlicht an?", "Ist das Licht im Wohnen an", "morgen um 7 Wohnzimmerlicht an",
                  "Neue Wohnzimmerlampe an der Decke montieren morgen", "Esstisch aus Eiche bestellen", "Wohnzimmer Fernseher aus",
                  "Schlafzimmer Fenster auf, Heizung aus", "Ruf das Wohnzimmer an", "Alle Lichter aus außer Esszimmer", "Licht in 10 Minuten aus"]:
            with self.subTest(s):
                self.assertNotEqual(erkenne(s, MI, LAMPEN + ["Essen"]).art, "licht")

if __name__ == "__main__":
    unittest.main()
