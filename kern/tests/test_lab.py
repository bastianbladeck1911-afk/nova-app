import atexit as _atexit, os as _os, shutil as _shutil, tempfile as _tempfile
if not _os.path.basename(_tempfile.gettempdir()).startswith("nova-testlauf-"):   # ein Ordner je Testlauf, am Ende weg: nichts bleibt in /tmp liegen
    _tempfile.tempdir = _tempfile.mkdtemp(prefix="nova-testlauf-")
    _atexit.register(_shutil.rmtree, _tempfile.tempdir, ignore_errors=True)
import json, random, sys, tempfile, unittest
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import lab  # noqa: E402
import lab_handel as H  # noqa: E402
from budget import Budget  # noqa: E402

S = H.pruefe({"name": "T", "idee": "x", "signal": "ausbruch", "richtung": "beide", "takt": "1d", "maerkte": ["SPY"], "schnell": 5, "langsam": 20,
              "fenster": 5, "rsi_fenster": 14, "rsi_tief": 30, "rsi_hoch": 70, "hebel": 2, "einsatz": 0.5, "max_positionen": 2,
              "stopp": 0.05, "ziel": 0.2, "nachzug": 0})
T = 1_800_000_000.0


def konto(bar=100.0):
    return {"bar": bar, "positionen": [], "trades": []}


class Markt:
    MAERKTE, TAKT = lab.M.MAERKTE, lab.M.TAKT
    def __init__(self, kurs=100.0): self.kurs = kurs
    def kerzen(self, m, takt): return [[T - 86400 * (80 - i), self.kurs, self.kurs, self.kurs, self.kurs] for i in range(81)]
    fertig = staticmethod(lab.M.fertig)
    def offen(self, m, jetzt): return True
    def schlagzeilen(self, n=8): return []


def neues_lab(**k):
    b = Budget(Path(tempfile.mkdtemp()) / "k.json", zugang_vorhanden=False)
    return lab.Lab(Path(tempfile.mkdtemp()), lambda *a: None, b, markt=Markt(), **k)


class Handel(unittest.TestCase):
    def test_pruefen(self):
        self.assertIsNone(H.pruefe({**S, "signal": "os.system"}))
        self.assertIsNone(H.pruefe({**S, "maerkte": ["XYZ"]}))
        self.assertIsNone(H.pruefe({**S, "hebel": float("nan")}))
        self.assertEqual(H.pruefe({**S, "hebel": 100, "einsatz": 7})["hebel"], 5)

    def test_gewinn_verlust_gebuehren(self):
        for seite, kurs, plus in ((1, 110, True), (1, 90, False), (-1, 90, True), (-1, 110, False), (1, 100, False)):
            k = konto(); H.oeffne(k, S, "SPY", seite, 100, T)
            H.schliesse(k, k["positionen"][0], kurs, T, "x")
            self.assertEqual(k["bar"] > 100, plus, (seite, kurs))
            self.assertAlmostEqual(k["bar"] - 100, k["trades"][0]["ergebnis"], delta=0.02)

    def test_nie_unter_null(self):
        k = konto(); H.oeffne(k, S, "SPY", -1, 100, T)
        H.schliesse(k, k["positionen"][0], 10000, T, "x")
        self.assertGreaterEqual(k["bar"], 0)

    def test_stopp_vor_ziel_und_kurssprung(self):
        k = konto(); H.oeffne(k, S, "SPY", 1, 100, T)
        H.pruefe_ausstieg(k, S, k["positionen"][0], [T, 100, 130, 90, 100], T)
        self.assertEqual((k["trades"][0]["grund"], k["trades"][0]["ausstieg"]), ("Stopp", 95.0))
        k = konto(); H.oeffne(k, S, "SPY", 1, 100, T)
        H.pruefe_ausstieg(k, S, k["positionen"][0], [T, 40, 41, 39, 40], T)
        self.assertEqual((k["trades"][0]["grund"], k["trades"][0]["ausstieg"]), ("Zwangsauflösung", 40))

    def test_probelauf_verraet_keine_zukunft(self):
        z = random.Random(1); p = 100.0; k = []
        for i in range(200):
            o = p; p *= 1 + z.uniform(-0.03, 0.032)
            k.append([T + i * 86400, o, max(o, p) * 1.005, min(o, p) * 0.995, p])
        a = H.probelauf(S, {"SPY": k[:150]}, T, T + 150 * 86400)
        b = H.probelauf(S, {"SPY": k}, T, T + 150 * 86400)
        self.assertEqual(a, b)
        self.assertGreater(a["trades"], 0)


class Regeln(unittest.TestCase):
    def mit_bot(self, wert, alter=0):
        l = neues_lab()
        b = l.neuer_bot(dict(S), 100.0, 1, None, None, T - alter); b["eingezahlt"] = 100
        b["konto"]["bar"] = wert; l.d["bots"].append(b); l.d["an"] = True
        l.regeln(b, T, random.Random(2))
        return l, b

    def test_dreissig_prozent(self):
        l, b = self.mit_bot(69.9)
        self.assertEqual((b["status"], len(l.d["gesucht"]), l.d["gesucht"][0]["generation"]), ("archiv", 1, 2))
        self.assertTrue(b["ende"]["lehren"])

    def test_verdoppelt_teilt_gewinn(self):
        l, b = self.mit_bot(240)
        self.assertEqual([round(x["konto"]["bar"]) for x in l.d["bots"]], [120, 120])
        self.assertEqual([x["start"] for x in l.d["bots"]], [120, 120])
        self.assertNotEqual(l.d["bots"][1]["strategie"], b["strategie"])
        self.assertAlmostEqual(l.sicht(T)["vermoegen"], 240); self.assertEqual(l.sicht(T)["eingezahlt"], 100)

    def test_vier_wochen(self):
        l, b = self.mit_bot(130, 29 * 86400)
        self.assertEqual((b["status"], b["abschnitt_start"], b["start"]), ("aktiv", 130, 100))
        l, b = self.mit_bot(95, 29 * 86400)
        self.assertEqual(b["status"], "archiv")
        l, b = self.mit_bot(95, 3 * 86400)
        self.assertEqual(b["status"], "aktiv")

    def test_ohne_claude_kein_bot_und_kein_absturz(self):
        l = neues_lab(); l.befehl("start"); l.runde(T)
        self.assertEqual((len(l.d["bots"]), len(l.d["gesucht"])), (0, 1))
        self.assertTrue(lab.Lab(l.datei.parent, None, l.budget).d["an"])
        versuche = []
        l.entwirf = lambda j: versuche.append(j)
        l.d.pop("fehlversuch", None); l.runde(T + 1); l.runde(T + 601)
        self.assertEqual(len(versuche), 1)

    def test_kaputter_stand_wird_nicht_ueberschrieben(self):
        o = Path(tempfile.mkdtemp()); (o / "stand.json").write_text("{halb")
        with self.assertRaises(ValueError):
            lab.Lab(o, None, None)

    def test_trader_lesen_zaehlt_suchgebuehr_und_nur_einmal(self):
        antwort = {"stop_reason": "end_turn", "usage": {"input_tokens": 1000, "output_tokens": 100, "server_tool_use": {"web_search_requests": 2}},
                   "content": [{"type": "text", "text": "Ich suche."}, {"type": "web_search_tool_result"}, {"type": "text", "text": "- A: B"}]}
        rufe = []
        b = Budget(Path(tempfile.mkdtemp()) / "k.json", zugang_vorhanden=True)
        l = lab.Lab(Path(tempfile.mkdtemp()), lambda *a: rufe.append(1) or {"status": 200, "inhalt": json.dumps(antwort)}, b, markt=Markt())
        l.lies_trader(T); l.lies_trader(T + 3600)
        self.assertEqual((len(rufe), l.d["recherche"]["text"]), (1, "- A: B"))
        self.assertGreater(l.d["kosten"]["summe"], 0.02)
        self.assertIn("A: B", l.lesestoff(T + 60))

    def test_boerse_zu_kein_kauf(self):
        l = neues_lab(); b = l.neuer_bot(dict(S), 100.0, 1, None, None, T); l.d["bots"].append(b)
        l.markt.offen = lambda m, j: False
        alt = H.signal; H.signal = lambda *a: 1
        try:
            l.handle(b, T)
            self.assertEqual(b["konto"]["positionen"], [])
            l.markt.offen = lambda m, j: True
            l.handle(b, T)
            self.assertEqual(len(b["konto"]["positionen"]), 1)
        finally:
            H.signal = alt

    def test_teilkerze_wird_neu_geholt(self):
        k = [[T - 86400, 1, 1, 1, 1], [T, 1, 1, 1, 1]]
        self.assertTrue(lab.M.veraltet(k, "1d", T + 86000, T + 86500))
        self.assertFalse(lab.M.veraltet(k, "1d", T + 100, T + 600))

    def test_aktiensplit_aendert_nichts(self):
        k = konto(); H.oeffne(k, S, "SPY", -1, 100, T); p = k["positionen"][0]; p["bezug"] = [T, 100]
        vorher = H.gesamt(k, T)
        H.gleiche_ab(p, [[T, 10, 10, 10, 10]]); p["kurs"] = 10.0
        self.assertAlmostEqual(H.gesamt(k, T), vorher)

    def test_ein_markt_nutzt_nicht_die_zukunft_des_anderen(self):
        s = {**S, "maerkte": ["SPY", "QQQ"], "max_positionen": 1, "richtung": "long"}
        alt = H.signal
        H.signal = lambda s, k: 1 if k[-1][1] == (7 if len(k) == 1 else 8) else 0
        try:
            a = [[T, 7, 7, 7, 7], [T + 86400, 100, 100, 100, 100], [T + 172800, 100, 200, 100, 100]]
            b = [[T, 1, 1, 1, 1], [T + 86400, 8, 8, 8, 8], [T + 172800, 50, 50, 50, 50]]
            self.assertEqual(H.probelauf(s, {"SPY": a, "QQQ": b}, T, T + 259200)["trades"], 1)
        finally:
            H.signal = alt

    def test_abrechnung_wartet_auf_offene_boerse(self):
        l = neues_lab(); b = l.neuer_bot(dict(S), 100.0, 1, None, None, T); l.d["bots"].append(b)
        H.oeffne(b["konto"], S, "SPY", 1, 100, T); b["konto"]["bar"] = 0
        l.markt.offen = lambda m, j: False
        l.regeln(b, T)
        self.assertEqual(b["status"], "aktiv")
        l.markt.offen = lambda m, j: True
        l.regeln(b, T)
        self.assertEqual(b["status"], "archiv")

    def test_einzelpause_zaehlt_nicht(self):
        l = neues_lab(); b = l.neuer_bot(dict(S), 100.0, 1, None, None, T); l.d["bots"].append(b)
        l.befehl("pause", b["id"]); b["pause_seit"] -= 29 * 86400; l.befehl("start", b["id"])
        self.assertAlmostEqual(b["abschnitt_beginn"], T + 29 * 86400, delta=5)

    def test_lesestoff_ohne_markdown(self):
        self.assertEqual(lab.schlicht("- **A**: x\n- B: y"), "• A: x\n\n• B: y")

    def test_neu_weckt_hoechstens_jede_minute(self):
        l = neues_lab()
        self.assertTrue(l.befehl("neu")); self.assertTrue(l.wecker.is_set()); l.wecker.clear()
        l.d["letzte_runde"] = lab.time.time()
        l.befehl("neu"); self.assertFalse(l.wecker.is_set())
        self.assertFalse(l.d["an"])

    def test_pause_haelt_stopps(self):
        l = neues_lab(); b = l.neuer_bot(dict(S), 100.0, 1, None, None, T); l.d["bots"].append(b); l.d["an"] = True
        H.oeffne(b["konto"], S, "SPY", 1, 120, T - 100)
        self.assertTrue(l.befehl("pause", b["id"]))
        l.handle(b, T)
        self.assertEqual((len(b["konto"]["positionen"]), b["konto"]["trades"][0]["grund"] in ("Stopp", "Zwangsauflösung")), (0, True))


if __name__ == "__main__":
    unittest.main()
