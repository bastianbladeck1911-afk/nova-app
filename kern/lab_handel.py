"""Spielgeld-Handel: Strategien als geprüfte Zahlenwerke, ein Rechenweg für Probelauf und laufenden Betrieb.

Eine Strategie ist nie Programmcode, sondern nur Werte in festen Grenzen. Signale entstehen aus abgeschlossenen Kerzen,
gekauft wird zum nächsten Kurs. Gebühren, Kursrutsch, Finanzierung von Hebel und Leerverkauf und die Zwangsauflösung
werden abgezogen. Nicht nachgebildet: Währungsschwankungen, Steuern, Dividenden.
"""
from __future__ import annotations

import random

from lab_markt import MAERKTE, TAKT

GEBUEHR = 0.0015                      # Gebühr und Kursrutsch je Seite, auf den gehandelten Wert
FINANZ_TAG = 0.0002                   # je Tag auf geliehenes Geld (Hebel) bzw. den Wert eines Leerverkaufs
AUFLOESUNG = 0.9                      # ist so viel vom Einsatz weg, wird zwangsweise geschlossen
SIGNALE, RICHTUNGEN = ("trend", "ausbruch", "rueckkehr"), ("long", "short", "beide")
GRENZEN = {"schnell": (3, 50, int), "langsam": (10, 200, int), "fenster": (5, 120, int), "rsi_fenster": (5, 30, int),
           "rsi_tief": (10, 45, int), "rsi_hoch": (55, 90, int), "hebel": (1, 5, int), "einsatz": (0.05, 0.5, float),
           "max_positionen": (1, 6, int), "stopp": (0.01, 0.25, float), "ziel": (0.02, 1.0, float), "nachzug": (0.0, 0.25, float)}


def pruefe(roh) -> dict | None:
    """Beliebige Eingabe → gültige Strategie (Werte in die Grenzen geholt) oder None."""
    if not isinstance(roh, dict) or roh.get("signal") not in SIGNALE or roh.get("richtung") not in RICHTUNGEN or roh.get("takt") not in TAKT:
        return None
    maerkte = [m for m in dict.fromkeys(roh.get("maerkte") or []) if m in MAERKTE][:16]
    if not maerkte:
        return None
    s = {"name": " ".join(str(roh.get("name", "Ohne Namen")).split())[:40], "idee": " ".join(str(roh.get("idee", "")).split())[:400],
         "signal": roh["signal"], "richtung": roh["richtung"], "takt": roh["takt"], "maerkte": maerkte}
    for feld, (unten, oben, art) in GRENZEN.items():
        w = roh.get(feld)
        if isinstance(w, bool) or not isinstance(w, (int, float)) or w != w:
            return None
        s[feld] = art(min(oben, max(unten, w)))
    s["langsam"] = max(s["langsam"], s["schnell"] + 3)
    s["einsatz"], s["stopp"] = round(s["einsatz"], 3), round(s["stopp"], 4)
    return s


def abwandeln(s: dict, zufall: random.Random) -> dict:
    """Der Klon handelt ähnlich, aber nicht gleich – sonst wären zwei Bots nur einer mit halbem Geld."""
    n = dict(s, maerkte=list(s["maerkte"]))
    for feld in zufall.sample(("schnell", "langsam", "fenster", "rsi_fenster", "stopp", "ziel", "einsatz"), 3):
        n[feld] = n[feld] * zufall.choice((0.75, 0.85, 1.2, 1.35))
    frei = [m for m in MAERKTE if m not in n["maerkte"]]
    if frei:
        neu = zufall.choice(frei)
        if len(n["maerkte"]) >= 16:
            n["maerkte"].pop(zufall.randrange(len(n["maerkte"])))
        n["maerkte"].append(neu)
    n["name"] = (s["name"] + " · Klon")[:40]
    return pruefe(n) or s


def _ema(werte: list, n: int) -> float:
    a, e = 2 / (n + 1), werte[0]
    for w in werte[1:]:
        e += a * (w - e)
    return e


def signal(s: dict, k: list) -> int:
    """Aus abgeschlossenen Kerzen: +1 steigend setzen, -1 fallend setzen, 0 nichts."""
    brauche = max(s["langsam"] * 3, s["fenster"] + 2, s["rsi_fenster"] + 2)
    if len(k) < min(brauche, s["langsam"] + 5, 60) or len(k) < max(s["fenster"] + 2, s["rsi_fenster"] + 2):
        return 0
    c = [z[4] for z in k[-brauche:]]
    r = 0
    if s["signal"] == "trend":
        jetzt = _ema(c, s["schnell"]) - _ema(c, s["langsam"])
        vorher = _ema(c[:-1], s["schnell"]) - _ema(c[:-1], s["langsam"])
        r = 1 if jetzt > 0 >= vorher else (-1 if jetzt < 0 <= vorher else 0)
    elif s["signal"] == "ausbruch":
        davor = k[-s["fenster"] - 1:-1]
        r = 1 if c[-1] > max(z[2] for z in davor) else (-1 if c[-1] < min(z[3] for z in davor) else 0)
    else:
        d = [b - a for a, b in zip(c[-s["rsi_fenster"] - 1:], c[-s["rsi_fenster"]:])]
        hoch, tief = sum(x for x in d if x > 0), -sum(x for x in d if x < 0)
        rsi = 100.0 if tief == 0 else 100 - 100 / (1 + hoch / tief)
        r = 1 if rsi < s["rsi_tief"] else (-1 if rsi > s["rsi_hoch"] else 0)
    if s["richtung"] == "long":
        return max(r, 0)
    if s["richtung"] == "short":
        return min(r, 0)
    return r


# ---------------------------------------------------------------- Konto

def wert(p: dict, kurs: float, zeit: float) -> float:
    bewegung = p["seite"] * (kurs / p["einstieg"] - 1)
    gross = p["einsatz"] * p["hebel"]
    geliehen = gross - p["einsatz"] if p["seite"] > 0 else gross
    finanz = geliehen * FINANZ_TAG * max(0.0, zeit - p["zeit"]) / 86400
    return max(0.0, p["einsatz"] + gross * bewegung - finanz)


def gesamt(konto: dict, zeit: float) -> float:
    return konto["bar"] + sum(wert(p, p.get("kurs", p["einstieg"]), zeit) for p in konto["positionen"])


def schliesse(konto: dict, p: dict, kurs: float, zeit: float, grund: str) -> dict:
    zurueck = max(0.0, wert(p, kurs, zeit) - p["einsatz"] * p["hebel"] * (kurs / p["einstieg"]) * GEBUEHR)
    konto["bar"] += zurueck
    konto["positionen"].remove(p)
    t = {"markt": p["markt"], "seite": p["seite"], "hebel": p["hebel"], "einstieg": p["einstieg"], "ausstieg": kurs,
         "auf": p["zeit"], "zu": zeit, "einsatz": round(p["einsatz"], 2), "ergebnis": round(zurueck - p["einsatz"] - p.get("gebuehr", 0), 2), "grund": grund}
    konto["trades"].append(t)
    return t


def oeffne(konto: dict, s: dict, markt: str, seite: int, kurs: float, zeit: float) -> bool:
    if len(konto["positionen"]) >= s["max_positionen"] or any(p["markt"] == markt for p in konto["positionen"]):
        return False
    einsatz = min(gesamt(konto, zeit) * s["einsatz"], konto["bar"] / (1 + s["hebel"] * GEBUEHR))
    if einsatz < 1.0:
        return False
    gebuehr = einsatz * s["hebel"] * GEBUEHR
    konto["bar"] -= einsatz + gebuehr
    konto["positionen"].append({"markt": markt, "seite": seite, "hebel": s["hebel"], "einsatz": einsatz, "einstieg": kurs,
                                "best": kurs, "kurs": kurs, "zeit": zeit, "gebuehr": round(gebuehr, 4)})
    return True


def gleiche_ab(p: dict, k: list):
    """Aktiensplit: Der Anbieter rechnet alte Kurse rückwirkend um – die Position muss mitgehen."""
    if not p.get("bezug"):
        return
    zeit, alt = p["bezug"]
    neu = next((z[4] for z in reversed(k) if z[0] == zeit), None)
    if neu is None:
        return
    f = neu / alt
    if abs(f - 1) > 0.2:
        for feld in ("einstieg", "best", "kurs"):
            p[feld] *= f
        p["bezug"] = [zeit, neu]


def pruefe_ausstieg(konto: dict, s: dict, p: dict, kerze: list, zeit: float) -> bool:
    """Eine abgeschlossene Kerze gegen Zwangsauflösung, Stopp, Nachzug und Ziel. Bei Zweifel zählt das Schlechtere zuerst."""
    _, o, h, l, c = kerze
    seite, ein = p["seite"], p["einstieg"]
    schlecht, gut = (l, h) if seite > 0 else (h, l)
    grenzen = [(ein * (1 - seite * AUFLOESUNG / p["hebel"]), "Zwangsauflösung"), (ein * (1 - seite * s["stopp"]), "Stopp")]
    if s["nachzug"] > 0:
        grenzen.append((p["best"] * (1 - seite * s["nachzug"]), "Nachzug"))
    marke, grund = max(grenzen, key=lambda g: seite * g[0])           # die zuerst erreichte
    if seite * (schlecht - marke) <= 0:
        kurs = o if seite * (o - marke) < 0 else marke                # Kurssprung über Nacht: zum schlechteren Kurs
        if seite * (kurs - ein * (1 - seite * AUFLOESUNG / p["hebel"])) <= 0:
            grund = "Zwangsauflösung"
        schliesse(konto, p, kurs, zeit, grund)
        return True
    ziel = ein * (1 + seite * s["ziel"])
    if ziel > 0 and seite * (gut - ziel) >= 0:
        schliesse(konto, p, ziel, zeit, "Ziel")
        return True
    p["best"] = max(p["best"], h) if seite > 0 else min(p["best"], l)
    p["kurs"] = c
    return False


def probelauf(s: dict, daten: dict, von: float, bis: float, start: float = 100.0) -> dict:
    """Strategie über vergangene Kerzen laufen lassen. daten: Markt → Kerzen (aufsteigend)."""
    konto = {"bar": start, "positionen": [], "trades": []}
    zeiten = sorted({z[0] for m in s["maerkte"] for z in daten.get(m, []) if von <= z[0] < bis})
    stand = {m: {z[0]: i for i, z in enumerate(daten.get(m, []))} for m in s["maerkte"]}
    offen: dict = {}
    hoch, rueckgang, tief = start, 0.0, start
    dauer = TAKT[s["takt"]][0]
    for t in zeiten:
        ende = t + dauer
        da = [(m, stand[m][t]) for m in s["maerkte"] if t in stand[m]]
        for m, i in da:                                                # erst alle Eröffnungen: nichts weiß, wie die Kerzen enden
            kerze = daten[m][i]
            r = offen.pop(m, 0)                                         # Signal der vorigen Kerze: jetzt zur Eröffnung handeln
            p = next((x for x in konto["positionen"] if x["markt"] == m), None)
            if r and p and p["seite"] != r:
                schliesse(konto, p, kerze[1], t, "Gegensignal")
                p = None
            if r and not p:
                oeffne(konto, s, m, r, kerze[1], t)
        for m, i in da:
            p = next((x for x in konto["positionen"] if x["markt"] == m), None)
            if p:
                pruefe_ausstieg(konto, s, p, daten[m][i], ende)
            n = signal(s, daten[m][max(0, i - 620):i + 1])
            if n:
                offen[m] = n
        g = gesamt(konto, t + dauer)
        hoch, tief = max(hoch, g), min(tief, g)
        rueckgang = max(rueckgang, 1 - g / hoch)
    ende = gesamt(konto, bis)
    return {"gewinn": round(ende / start - 1, 4), "rueckgang": round(rueckgang, 4), "tiefstand": round(tief / start - 1, 4),
            "trades": len(konto["trades"]) + len(konto["positionen"]),
            "treffer": round(sum(t["ergebnis"] > 0 for t in konto["trades"]) / len(konto["trades"]), 3) if konto["trades"] else 0.0}


def auswertung(trades: list) -> dict:
    """Womit hat der Bot verdient, womit verloren."""
    def sammle(f):
        s: dict = {}
        for t in trades:
            e = s.setdefault(f(t), [0, 0.0])
            e[0] += 1
            e[1] = round(e[1] + t["ergebnis"], 2)
        return dict(sorted(s.items(), key=lambda x: x[1][1]))
    return {"anzahl": len(trades), "summe": round(sum(t["ergebnis"] for t in trades), 2), "markt": sammle(lambda t: t["markt"]),
            "seite": sammle(lambda t: "steigend" if t["seite"] > 0 else "fallend"), "grund": sammle(lambda t: t["grund"])}
