import atexit as _atexit, os as _os, shutil as _shutil, tempfile as _tempfile
if not _os.path.basename(_tempfile.gettempdir()).startswith("nova-testlauf-"):   # ein Ordner je Testlauf, am Ende weg: nichts bleibt in /tmp liegen
    _tempfile.tempdir = _tempfile.mkdtemp(prefix="nova-testlauf-")
    _atexit.register(_shutil.rmtree, _tempfile.tempdir, ignore_errors=True)
import json, sys, tempfile, unittest
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import schnell  # noqa: E402
from budget import Budget  # noqa: E402


def budget():
    return Budget(Path(tempfile.mkdtemp()) / "k.json", zugang_vorhanden=True, ablauf=datetime.now() + timedelta(days=5))


def tresor_mit(text, stop="end_turn", status=200):
    d = {"stop_reason": stop, "content": [{"type": "text", "text": text}], "usage": {"input_tokens": 1000, "output_tokens": 100}}
    return lambda a, w=0: {"status": status, "inhalt": json.dumps(d)}


class Schnell(unittest.TestCase):
    def test_antwort_und_preis(self):
        b = budget()
        self.assertEqual(schnell.antworte(tresor_mit("Rund 2962 Meter."), b, "Wie hoch ist die Zugspitze?", "", []), "Rund 2962 Meter.")
        self.assertAlmostEqual(b.daten["verbraucht"], 1000 * 2e-6 + 100 * 10e-6)

    def test_weiter_und_fehler(self):
        for t in (tresor_mit("WEITER"), tresor_mit("Das weiß ich nicht. WEITER"), tresor_mit("halb", stop="max_tokens"),
                  tresor_mit("x", status=500), tresor_mit("")):
            self.assertIsNone(schnell.antworte(t, budget(), "Wie hoch ist die Zugspitze?", "", []))

    def test_offensichtliches_gar_nicht_erst_fragen(self):
        def verboten(*a): raise AssertionError("Aufruf")
        for f in ("Was sind die Nachrichten?", "Wann ist mein Zahnarzttermin?", "Hat der Baumarkt noch offen?", "Ich wohne jetzt in Ulm", "Ich bin daheim in Ulm", "Wer ist derzeit Bundeskanzler?", "Wie ist das Wetter in Rom?", "Wann fährt der nächste Zug?"):
            self.assertIsNone(schnell.antworte(verboten, budget(), f, "", []), f)

    def test_ohne_guthaben_kein_aufruf(self):
        def verboten(*a): raise AssertionError("Aufruf")
        self.assertIsNone(schnell.antworte(verboten, Budget(Path(tempfile.mkdtemp()) / "k.json"), "Wie hoch?", "", []))

    def test_verlauf(self):
        d = Path(tempfile.mkdtemp()) / ".frag" / "verlauf.jsonl"
        self.assertEqual(schnell.lies_verlauf(d), [])
        schnell.merke(d, "Frage eins", "Antwort eins")
        with open(d, "a") as f:
            f.write('kaputt\n' + json.dumps({"zeit": "2020-01-01T00:00:00", "wer": "du", "text": "alt"}) + "\n")
            f.write(json.dumps({"zeit": datetime.now().isoformat(timespec="seconds"), "wer": "routine", "text": "Werkstatt"}) + "\n")
            f.write(json.dumps({"zeit": datetime.now().isoformat(timespec="seconds"), "wer": "du", "text": "offen"}) + "\n")
        self.assertEqual(schnell.lies_verlauf(d), [{"role": "user", "content": "Frage eins"}, {"role": "assistant", "content": "Antwort eins"}])

    def test_hausbezug_und_trennzeichen(self):
        self.assertFalse(schnell.HAUSFRAGE.search("Wie hoch ist die Zugspitze?"))
        self.assertTrue(schnell.HAUSFRAGE.search("Ist in der Küche gerade Licht an?"))
        d = Path(tempfile.mkdtemp()) / "v" / "verlauf.jsonl"
        schnell.merke(d, "a\u2028b", "c")
        self.assertEqual(len(d.read_text(encoding="utf-8").splitlines()), 2)

    def test_nachfrage(self):
        d = Path(tempfile.mkdtemp()) / "v" / "verlauf.jsonl"
        self.assertFalse(schnell.ist_nachfrage("Und ein hartes", d))
        schnell.merke(d, "Wie lange kocht ein weiches Ei?", "Fünf Minuten.")
        self.assertTrue(schnell.ist_nachfrage("Und ein hartes", d))
        for t in ("Und schreib Anna eine Mail", "Und die Mülltonne muss raus", "Ein hartes", "Und erinnere mich daran"):
            self.assertFalse(schnell.ist_nachfrage(t, d), t)
        import time
        self.assertFalse(schnell.ist_nachfrage("Und ein hartes", d, time.time() + 3600))

    def test_daten(self):
        t = schnell.daten_block("Ulm", None, [{"name": "Küche", "temperatur": 21.0, "geraete": [{"art": "light", "name": "Küche", "an": False}]}], datetime(2026, 12, 3, 20, 0))
        self.assertIn("Raum Küche: Küche: aus; Temperatur 21.0 °C", t)


if __name__ == "__main__":
    unittest.main()
