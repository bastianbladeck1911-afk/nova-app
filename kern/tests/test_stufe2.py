import atexit as _atexit, os as _os, shutil as _shutil, tempfile as _tempfile
if not _os.path.basename(_tempfile.gettempdir()).startswith("nova-testlauf-"):   # ein Ordner je Testlauf, am Ende weg: nichts bleibt in /tmp liegen
    _tempfile.tempdir = _tempfile.mkdtemp(prefix="nova-testlauf-")
    _atexit.register(_shutil.rmtree, _tempfile.tempdir, ignore_errors=True)
import json, sys, tempfile, unittest
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import stufe2  # noqa: E402
from absicht import erkenne  # noqa: E402
from budget import Budget  # noqa: E402

T = datetime(2026, 12, 3, 12, 0)
LAMPEN = ["Essen", "Wohnen", "Küche"]


def formular(**f):
    return {"art": "auftrag", "titel": "", "wann": "", "bis": "", "aktion": "keine", "ziel": "", "wert": 0, **f}


def tresor_mit(f, status=200, **mehr):
    antwort = {"stop_reason": "end_turn", "content": [{"type": "text", "text": json.dumps(f)}], "usage": {"input_tokens": 500, "output_tokens": 60}, **mehr}
    return lambda anfrage, warten=0: {"ok": True, "status": status, "inhalt": json.dumps(antwort)}


def deute(text, f, **k):
    b = Budget(Path(tempfile.mkdtemp()) / "k.json", zugang_vorhanden=True)
    return stufe2.deute(tresor_mit(f, **k), b, text, T, LAMPEN, erkenne(text, T, LAMPEN)), b


class Licht(unittest.TestCase):
    def an(self, text, ziel="wohnen", aktion="aus", wert=0):
        return deute(text, formular(art="licht", ziel=ziel, aktion=aktion, wert=wert))[0]

    def test_gute_bitte(self):
        a = self.an("Im Wohnzimmer ist es mir zu dunkel", aktion="hell", wert=80)
        self.assertEqual((a.art, a.licht), ("licht", {"aktion": "hell", "ziel": "wohnen", "wert": 80}))

    def test_schaltet_nie(self):
        for text, ziel in (("Im Wohnzimmer das Licht nicht ausmachen", "wohnen"), ("Wohnzimmer Fernseher dunkler", "wohnen"),
                           ("Wenn ich gehe Wohnzimmerlicht aus", "wohnen"), ("Morgen früh Wohnzimmer dunkel", "wohnen"),
                           ("Im Gästezimmer ist es zu hell", "wohnen"), ("Im Gästezimmer ist es zu hell", "alle"),
                           ("Das Wohnzimmer finde ich schön", "wohnen"), ("Warum ist es im Wohnzimmer so dunkel", "wohnen"),
                           ("Gleich brauche ich es im Wohnzimmer hell", "wohnen"), ("Bei Sonnenuntergang das Wohnzimmer bitte hell", "wohnen"),
                           ("Im Wohnzimmer ist die Lampe kaputt", "wohnen"), ("Ich frage mich ob im Keller oder Wohnzimmer Licht brennt", "wohnen"),
                           ("Sag Oma im Wohnzimmer sei es hell genug", "wohnen"), ("Mach es im Wohnzimmer hell und schreib Anna eine Mail", "wohnen"),
                           ("Wohnzimmer hell und erinnere Anna ans Essen", "wohnen")):
            a = self.an(text, ziel)
            self.assertNotEqual(a and a.art, "licht", text)

    def test_richtung_muss_passen(self):
        self.assertEqual(self.an("Im Wohnzimmer ist es zu dunkel").art, "auftrag")
        self.assertEqual(self.an("Im Wohnzimmer ist es zu hell", aktion="an").art, "auftrag")
        self.assertEqual(self.an("Im Wohnzimmer blendet es mich").art, "licht")

    def test_unbekanntes_ziel_oder_wert(self):
        self.assertEqual(self.an("Keller ist zu hell", "keller").art, "auftrag")
        self.assertEqual(self.an("Wohnzimmer zu dunkel", aktion="hell", wert=500).art, "auftrag")


class Rest(unittest.TestCase):
    def test_nur_wenn_unsicher(self):
        self.assertFalse(stufe2.noetig(erkenne("Esszimmerlicht aus", T, LAMPEN)))
        self.assertTrue(stufe2.noetig(erkenne("Die Mülltonne muss noch raus", T, LAMPEN)))

    def test_erinnerung_nur_bei_pflicht_und_ohne_geratene_zeit(self):
        a, _ = deute("Die Mülltonne muss noch raus", formular(art="erinnerung", titel="Mülltonne rausstellen", wann="2026-12-03T18:00"))
        self.assertEqual((a.art, a.wann), ("erinnerung", None))
        for text, art in (("Lösch den Zahnarzttermin", "termin"), ("Der Friseur fällt aus", "termin"), ("Verschieb das Treffen auf später", "termin"),
                          ("Schick Anna die Rechnung", "erinnerung"), ("Packliste Tauchurlaub", "erinnerung"), ("Anna muss die Mail noch schicken", "erinnerung")):
            self.assertEqual(deute(text, formular(art=art, titel="x", wann="2026-12-05T10:00"))[0].art, "auftrag", text)

    def test_widerspruch_traegt_nichts_ein(self):
        self.assertEqual(deute("Ich hätte gern gewusst ob morgen die Sonne scheint", formular(art="frage"))[0].art, "frage")
        self.assertEqual(deute("Ich wüsste gern wie hoch der Mount Everest ist", formular(art="frage"))[0].art, "frage")

    def test_so_ist_kein_sonntag(self):
        self.assertIsNone(erkenne("Alle sagen hier sei es so dunkel", T, LAMPEN).wann)
        self.assertEqual(erkenne("Am So Kuchen backen", T, LAMPEN).wann.weekday(), 6)

    def test_nicht_schaltet_nie(self):
        self.assertNotEqual(erkenne("Das Licht nicht ausmachen", T, LAMPEN).art, "licht")

    def test_fehler_laesst_alles_wie_vorher(self):
        for k in ({"status": 500}, {"stop_reason": "refusal"}, {"stop_reason": "max_tokens"}):
            self.assertIsNone(deute("Die Mülltonne muss noch raus", formular(), **k)[0], k)
        b = Budget(Path(tempfile.mkdtemp()) / "k.json", zugang_vorhanden=True)
        def weg(a, w=0): raise OSError
        self.assertIsNone(stufe2.deute(weg, b, "x y", T, LAMPEN, erkenne("x y", T, LAMPEN)))
        self.assertGreater(b.stand(T)["gesamt_eur"], 0)

    def test_ablehnung_pausiert_und_kostet_nichts(self):
        _, b = deute("Die Mülltonne muss noch raus", formular(), status=402)
        self.assertEqual((b.stand(T)["api_an"], b.stand(T)["gesamt_eur"]), (False, 0))

    def test_kosten_gebucht(self):
        _, b = deute("Die Mülltonne muss noch raus", formular())
        self.assertAlmostEqual(b.daten["verbraucht"], 500 * 0.1e-6 + 60 * 0.5e-6)

    def test_ohne_zugang_kein_aufruf(self):
        b = Budget(Path(tempfile.mkdtemp()) / "k.json")
        def verboten(*a): raise AssertionError("Aufruf ohne Zugang")
        self.assertIsNone(stufe2.deute(verboten, b, "x y", T, LAMPEN, erkenne("x y", T, LAMPEN)))

    def test_neues_guthaben(self):
        b = Budget(Path(tempfile.mkdtemp()) / "k.json", zugang_vorhanden=True)
        s = datetime(2026, 12, 25, 1)
        self.assertTrue(stufe2.pruefe_guthaben(tresor_mit({}), b, s))
        self.assertTrue(b.stand(s)["api_an"])


if __name__ == "__main__":
    unittest.main()
