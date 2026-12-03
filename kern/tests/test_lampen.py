import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from lampen import Gesperrt, Lampenliste, ist_lampe  # noqa: E402


def hue(kennung, name, raum, art="sultan_bulb", **mehr):
    return {"kennung": kennung, "name": name, "raum": raum, "art": art, "herkunft": "hue", "gruppe": False, **mehr}


def ha(kennung, name, **mehr):
    return {"kennung": kennung, "name": name, "herkunft": "ha", "bereich": "light", "plattform": "hue",
            "dimmbar": True, "gruppe": False, **mehr}


GUT = [
    hue("l1", "Wohnen Decke", "Wohnen", "ceiling_round"),
    hue("l2", "Sofa", "Wohnen", "floor_shade"),
    ha("light.kueche", "Küche", raum="Küche"),
]

# Alles hier muss abgelehnt werden – obwohl jede Kennung auf der Erlaubt-Liste steht.
SCHLECHT = {
    "Hue-Zwischenstecker, harmloser Name": hue("p1", "Ecke hinten", "Büro", "plug"),
    "Stecker mit falscher Art": hue("p2", "Steckdose Büro", "Büro", "sultan_bulb"),
    "unbekannte Hue-Art": hue("p3", "Ding", "Büro", "unknown_archetype"),
    "Hue-Gruppe": hue("g1", "Wohnung", "", "ceiling_round", gruppe=True),
    "Hue ohne Art": {"kennung": "n1", "name": "Flur", "herkunft": "hue", "gruppe": False},
    "Hue ohne Gruppenangabe": {"kennung": "n2", "name": "Flur", "herkunft": "hue", "art": "sultan_bulb"},
    "ohne Herkunft": {"kennung": "n3", "name": "Flur", "art": "sultan_bulb", "gruppe": False},
    "ohne Name": {"kennung": "n4", "herkunft": "hue", "art": "sultan_bulb", "gruppe": False},
    "ohne Kennung": {"name": "Flur", "herkunft": "hue", "art": "sultan_bulb", "gruppe": False},
    "leere Felder": {"kennung": "n5", "name": " ", "herkunft": "hue", "art": "", "gruppe": False},
    "Felder ohne Text": {"kennung": "n6", "name": None, "herkunft": "hue", "art": 7, "gruppe": False},
    "fremde Herkunft": {"kennung": "f1", "name": "Flur", "herkunft": "unbekannt", "art": "sultan_bulb", "gruppe": False},
    "HA-Schalter": ha("switch.buero", "Büro", bereich="switch"),
    "HA-Schaltaktor als Licht getarnt": ha("light.buero_aktor", "Büro", plattform="switch_as_x"),
    "HA nur an/aus": ha("light.ecke", "Ecke", dimmbar=False),
    "HA ohne Dimmangabe": {k: v for k, v in ha("light.ecke2", "Ecke").items() if k != "dimmbar"},
    "HA ohne Plattform": {k: v for k, v in ha("light.ecke3", "Ecke").items() if k != "plattform"},
    "HA ohne Bereich": {k: v for k, v in ha("light.ecke4", "Ecke").items() if k != "bereich"},
    "HA ohne Gruppenangabe": {k: v for k, v in ha("light.ecke5", "Ecke").items() if k != "gruppe"},
    "HA-Gruppe": ha("light.wohnung", "Wohnung", gruppe=True),
    "HA-Gruppe über Mitglieder": ha("light.alle", "Alle", mitglieder=["light.a", "switch.b"]),
    "HA-Gruppenplattform": ha("light.zone", "Zone", plattform="group"),
    "HA falsche Kennung bei Bereich light": ha("switch.getarnt", "Getarnt"),
    "HA-Szene": ha("scene.alles_aus", "Alles aus", bereich="scene"),
    "HA-Skript": ha("script.nacht", "Nacht", bereich="script"),
    "HA-Automation": ha("automation.abends", "Abends", bereich="automation"),
    "Name mit Server": hue("s1", "Nova-Server", "Büro"),
    "auf der Sperrliste": hue("x9", "Leselampe", "Büro", "table_shade"),
    "kein Wörterbuch": "light.irgendwas",
}
ERLAUBT = {g["kennung"] for g in GUT} | {g["kennung"] for g in SCHLECHT.values() if isinstance(g, dict) and isinstance(g.get("kennung"), str)}
SPERRE = frozenset({"x9"})


class Sperre(unittest.TestCase):
    def setUp(self):
        self.liste = Lampenliste(GUT + list(SCHLECHT.values()), erlaubt=ERLAUBT, sperrliste=SPERRE)

    def test_nur_lampen(self):
        self.assertEqual(sorted(l.kennung for l in self.liste.lampen), ["l1", "l2", "light.kueche"])

    def test_stecker_schaltaktoren_gruppen_fehlende_felder_abgelehnt(self):
        for was, g in SCHLECHT.items():
            with self.subTest(was):
                self.assertFalse(ist_lampe(g, frozenset(ERLAUBT), SPERRE))
                kennung = g.get("kennung") if isinstance(g, dict) else g
                for aktion in ("an", "aus", "hell", "farbe"):
                    with self.assertRaises(Gesperrt):
                        self.liste.befehl(kennung, aktion)

    def test_feste_liste(self):
        """Eine einwandfreie Lampe, die nicht auf der Liste steht, wird nie geschaltet. Ohne Liste gar nichts."""
        fremd = hue("l99", "Neue Lampe", "Flur")
        self.assertFalse(ist_lampe(fremd, frozenset(ERLAUBT)))
        self.assertEqual(Lampenliste(GUT + [fremd], erlaubt=set()).lampen, [])
        ohne = Lampenliste(GUT + [fremd], erlaubt={"l1"})
        self.assertEqual([l.kennung for l in ohne.lampen], ["l1"])
        with self.assertRaises(Gesperrt):
            ohne.befehl("l99", "aus")
        with self.assertRaises(TypeError):
            Lampenliste(GUT)                    # ohne Erlaubt-Liste lässt sich die Lampenliste nicht einmal anlegen

    def test_alles_aus_einzeln(self):
        befehle = self.liste.fuer_ziel("alle", "aus")
        self.assertEqual(sorted(b.kennung for b in befehle), ["l1", "l2", "light.kueche"])
        self.assertTrue(all(b.aktion == "aus" for b in befehle))

    def test_raum_und_name(self):
        self.assertEqual(sorted(b.kennung for b in self.liste.fuer_ziel("Wohnen", "an")), ["l1", "l2"])
        self.assertEqual([b.kennung for b in self.liste.fuer_ziel("sofa", "hell", 40)], ["l2"])
        self.assertEqual(self.liste.fuer_ziel("Büro", "aus"), [])       # im Büro gibt es nur Gesperrtes

    def test_szene_nie_mit_gesperrtem(self):
        self.assertEqual(len(self.liste.szene({"l1": 40})), 3)
        for k in ("p1", "p2", "x9", "g1", "scene.alles_aus", "light.buero_aktor", "light.wohnung"):
            with self.assertRaises(Gesperrt):
                self.liste.szene({"l1": 40, k: 100})

    def test_keine_fremde_aktion(self):
        for a in ("toggle", "szene", "skript", "neustart", ""):
            with self.assertRaises(Gesperrt):
                self.liste.befehl("l1", a)

    def test_namen_ohne_gesperrtes(self):
        self.assertNotIn("Büro", self.liste.namen())
        self.assertIn("Sofa", self.liste.namen())


if __name__ == "__main__":
    unittest.main()
