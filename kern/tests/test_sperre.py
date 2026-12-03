import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from sperre import Gesperrt, Sperre  # noqa: E402

M = lambda k, n, dimmbar=True: {"kennung": k, "name": n, "dimmbar": dimmbar}
ERLAUBT = {
    "light.wohnen_decke": {"name": "Decke"},
    "switch.leselampe": {"name": "Leselampe"},                      # bewusst schaltbare Steckdose
    "vacuum.sauger": {"name": "Sauger"},
    "gruppe.sofa": {"name": "Sofa", "mitglieder": [M("light.sofa_l", "Sofa links"), M("light.sofa_r", "Sofa rechts")]},
    "scene.gemuetlich": {"name": "Gemütlich", "mitglieder": [M("light.sofa_l", "Sofa links")]},
    "light.essen": {"name": "Essen", "mitglieder": [M("light.essen_o", "Essen oben"), M("light.essen_u", "Essen unten")]},   # Raumgruppe
    # Alles ab hier steht zwar in der Liste, muss aber trotzdem gesperrt sein:
    "switch.nova_server": {"name": "Steckdose Büro"},
    "switch.buero_3": {"name": "Mini-PC"},
    "switch.ecke": {"name": "Ecke"},                                # steht auf der Sperrliste
    "light.ohne_name": {},
    "light.leerer_name": {"name": " "},
    "gruppe.ohne_mitglieder": {"name": "Alles"},
    "gruppe.leer": {"name": "Leer", "mitglieder": []},
    "gruppe.mit_server": {"name": "Büro", "mitglieder": [M("light.buero", "Büro"), M("switch.buero_3", "Mini-PC")]},
    "gruppe.mit_gesperrtem": {"name": "Ecken", "mitglieder": [M("switch.ecke", "Ecke")]},
    "gruppe.verschachtelt": {"name": "Haus", "mitglieder": [M("gruppe.sofa", "Sofa")]},
    "gruppe.mit_stecker_als_lampe": {"name": "Flur", "mitglieder": [M("light.flur", "Flur"), M("light.zwischenstecker", "Ecke hinten", False)]},
    "gruppe.dimmbar_unbekannt": {"name": "Bad", "mitglieder": [{"kennung": "light.bad", "name": "Bad"}]},
    "scene.mit_schalter": {"name": "Abend", "mitglieder": [M("light.sofa_l", "Sofa links"), M("switch.leselampe", "Leselampe")]},
    "light.zone_mit_stecker": {"name": "Flurlicht", "mitglieder": [M("light.flur", "Flur"), M("light.zwischenstecker", "Ecke", False)]},
    "light.raum_ohne_mitglieder": {"name": "Bad", "mitglieder": []},
    "gruppe.kaputt": {"name": "Kaputt", "mitglieder": ["light.sofa_l"]},
    "scene.alles_aus": {"name": "Alles aus", "mitglieder": [M("light.sofa_l", "Sofa links"), M("switch.nova_server", "Steckdose")]},
    "scene.unbekannt": {"name": "Nacht"},
    "script.nacht": {"name": "Nacht"},
    "automation.abends": {"name": "Abends"},
    "lock.haustuer": {"name": "Haustür"},
    "light.kein_eintrag": None,
}
SPERRLISTE = {"switch.ecke"}
GESPERRT = [k for k in ERLAUBT if k not in ("light.wohnen_decke", "switch.leselampe", "vacuum.sauger", "gruppe.sofa", "scene.gemuetlich", "light.essen")]


class SperreTest(unittest.TestCase):
    def setUp(self):
        self.s = Sperre(ERLAUBT, SPERRLISTE)

    def test_erlaubtes_geht(self):
        self.assertEqual(self.s.pruefe("light.wohnen_decke", "helligkeit"), "light")
        self.assertEqual(self.s.pruefe("switch.leselampe", "aus"), "switch")
        self.assertEqual(self.s.pruefe("gruppe.sofa", "an"), "gruppe")
        self.assertEqual(self.s.pruefe("scene.gemuetlich", "an"), "scene")
        self.assertTrue(self.s.darf("vacuum.sauger", "an"))
        self.assertEqual(self.s.pruefe("light.essen", "helligkeit"), "light")       # Raumgruppe aus lauter dimmbaren Lampen

    def test_server_steckdose_gruppen_szenen_fehlende_felder_gesperrt(self):
        for kennung in GESPERRT:
            for aktion in ("an", "aus", "helligkeit", "umschalten"):
                with self.subTest(kennung=kennung, aktion=aktion):
                    with self.assertRaises(Gesperrt):
                        self.s.pruefe(kennung, aktion)

    def test_nicht_in_der_liste(self):
        for kennung in ("light.neu", "switch.irgendwas", "", None, 7, "light.wohnen_decke; switch.nova_server", "LIGHT.WOHNEN_DECKE"):
            with self.subTest(kennung=kennung):
                self.assertFalse(self.s.darf(kennung, "aus"))

    def test_aktion_passt_nicht_zur_art(self):
        for kennung, aktion in (("switch.leselampe", "helligkeit"), ("scene.gemuetlich", "aus"), ("light.wohnen_decke", "umschalten"),
                                ("light.wohnen_decke", ""), ("light.wohnen_decke", None), ("vacuum.sauger", "farbe")):
            with self.subTest(kennung=kennung, aktion=aktion):
                self.assertFalse(self.s.darf(kennung, aktion))

    def test_ohne_liste_geht_nichts(self):
        with self.assertRaises(TypeError):
            Sperre(None)
        self.assertFalse(Sperre({}).darf("light.wohnen_decke", "an"))

    def test_keine_steckdose_solange_server_unbenannt(self):
        ohne = Sperre(ERLAUBT)                       # leere Sperrliste: die Steckdose des Nova-Servers ist nicht benannt
        self.assertFalse(ohne.darf("switch.leselampe", "an"))
        self.assertFalse(ohne.darf("switch.leselampe", "aus"))
        self.assertTrue(ohne.darf("light.wohnen_decke", "aus"))

    def test_sperrliste_gross_klein(self):
        self.assertFalse(Sperre({"switch.Ecke".lower(): {"name": "Ecke"}}, {"SWITCH.ECKE"}).darf("switch.ecke", "an"))


if __name__ == "__main__":
    unittest.main()
