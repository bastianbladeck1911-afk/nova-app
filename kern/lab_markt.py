"""Kurse und Nachrichten für das Trading Lab – freie Quellen ohne Zugang. Nachrichten sind Daten, nie Aufträge."""
from __future__ import annotations

import html, json, re, time, urllib.parse, urllib.request
import xml.etree.ElementTree as ET

# Breites Band: US- und deutsche Aktien, ETFs, Rohstoffe, Krypto
MAERKTE = {
    "NVDA": "Nvidia", "AAPL": "Apple", "MSFT": "Microsoft", "AMZN": "Amazon", "META": "Meta", "GOOGL": "Alphabet", "TSLA": "Tesla",
    "AMD": "AMD", "PLTR": "Palantir", "COIN": "Coinbase", "MSTR": "Strategy", "NFLX": "Netflix", "SMCI": "Super Micro",
    "SAP.DE": "SAP", "SIE.DE": "Siemens", "RHM.DE": "Rheinmetall", "ALV.DE": "Allianz", "MBG.DE": "Mercedes-Benz",
    "SPY": "S&P 500", "QQQ": "Nasdaq 100", "IWM": "US-Nebenwerte", "EEM": "Schwellenländer", "XLE": "Energie", "SMH": "Halbleiter",
    "TLT": "US-Staatsanleihen", "GC=F": "Gold", "SI=F": "Silber", "CL=F": "Öl",
    "BTC-USD": "Bitcoin", "ETH-USD": "Ethereum", "SOL-USD": "Solana", "XRP-USD": "XRP", "DOGE-USD": "Dogecoin",
}
TAKT = {"1h": (3600, "3mo"), "1d": (86400, "2y")}
NACHRICHTEN = ("https://www.coindesk.com/arc/outboundfeeds/rss/", "https://www.cnbc.com/id/100003114/device/rss/rss.html",
               "https://www.cnbc.com/id/15839069/device/rss/rss.html", "https://www.tagesschau.de/wirtschaft/index~rss2.xml")
_puffer: dict = {}
_handel: dict = {}                   # Symbol → Zeit des letzten echten Kurses


def _hole(url: str, grenze: int = 4_000_000) -> bytes:
    a = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 nova-lab"})
    with urllib.request.urlopen(a, timeout=15) as r:
        return r.read(grenze)


def lies_kerzen(roh: bytes) -> list[list[float]]:
    """Antwort von Yahoo → [Zeit, Eröffnung, Hoch, Tief, Schluss], nur vollständige und plausible Zeilen."""
    d = json.loads(roh)["chart"]["result"][0]
    q = d["indicators"]["quote"][0]
    aus = []
    for t, o, h, l, c in zip(d.get("timestamp") or [], q["open"], q["high"], q["low"], q["close"]):
        if None in (o, h, l, c) or min(o, h, l, c) <= 0 or (aus and t <= aus[-1][0]):
            continue
        aus.append([int(t), float(o), max(h, o, c), min(l, o, c), float(c)])
    return aus


def kerzen(symbol: str, takt: str, hoechstalter: float = 540) -> list[list[float]]:
    schluessel = (symbol, takt)
    alt = _puffer.get(schluessel)
    if alt and time.time() - alt[0] < hoechstalter and not veraltet(alt[1], takt, alt[0], time.time()):
        return alt[1]
    url = "https://query1.finance.yahoo.com/v8/finance/chart/" + urllib.parse.quote(symbol) + f"?range={TAKT[takt][1]}&interval={takt}"
    roh = _hole(url)
    k = lies_kerzen(roh)
    _handel[symbol] = max(_handel.get(symbol, 0), json.loads(roh)["chart"]["result"][0].get("meta", {}).get("regularMarketTime") or 0)
    _puffer[schluessel] = (time.time(), k)
    return k


def leere(aelter: float):
    """Gepufferte Kurse verwerfen, die älter als so viele Sekunden sind."""
    for s, (abruf, _) in list(_puffer.items()):
        if time.time() - abruf >= aelter:
            _puffer.pop(s, None)


def veraltet(k: list, takt: str, abruf: float, jetzt: float) -> bool:
    """Ist seit dem Abruf eine Kerze zu Ende gegangen, wäre sie im Puffer nur halb – dann neu holen."""
    return any(abruf < z[0] + TAKT[takt][0] <= jetzt for z in k[-3:])


def fertig(k: list, takt: str, jetzt: float) -> list:
    """Nur abgeschlossene Kerzen – eine laufende Kerze würde die Zukunft verraten."""
    return [z for z in k if z[0] + TAKT[takt][0] <= jetzt]


def offen(symbol: str, jetzt: float) -> bool:
    """Wird gerade gehandelt? Zu alten Kursen (Börse zu) wird weder gekauft noch auf ein Signal verkauft."""
    return jetzt - _handel.get(symbol, 0) < 1800


def schlagzeilen(je: int = 8) -> list[str]:
    aus: list[str] = []
    for url in NACHRICHTEN:
        try:
            wurzel = ET.fromstring(_hole(url, 1_000_000))
            titel = [e.findtext("title") for e in wurzel.iter("item")]
            aus += [" ".join(re.sub(r"[<>\[\]{}]", " ", html.unescape(t)).split())[:160] for t in titel[:je] if t]
        except Exception:
            continue
    return aus
