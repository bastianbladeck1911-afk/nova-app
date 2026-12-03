"""Absichtserkennung, Stufe 1: Regeln. Kostet nichts, antwortet in Millisekunden.

Fünf Arten: licht · erinnerung · termin · auftrag · frage. Alles andere ist „unklar“ und geht an Stufe 2
(Claude Haiku mit festem Formular) – die ist hier bewusst noch nicht angeschlossen, damit kein Geld fließt.

Termin oder Erinnerung? Etwas, wo man hingeht oder das dauert, ist ein Termin. Etwas, das man tut, ist eine Erinnerung.
"""
from __future__ import annotations

import re
from dataclasses import dataclass, field
from datetime import datetime, timedelta

ARTEN = ("licht", "erinnerung", "termin", "auftrag", "frage", "unklar")

WOCHENTAGE = {
    "mo": 0, "montag": 0, "di": 1, "dienstag": 1, "mi": 2, "mittwoch": 2, "do": 3, "donnerstag": 3,
    "fr": 4, "freitag": 4, "sa": 5, "samstag": 5, "sonnabend": 5, "so": 6, "sonntag": 6,
}
MONATE = {"januar": 1, "februar": 2, "märz": 3, "april": 4, "mai": 5, "juni": 6, "juli": 7, "august": 8,
          "september": 9, "oktober": 10, "november": 11, "dezember": 12}
ZAHLWORT = {"ein": 1, "einer": 1, "eine": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8,
            "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12, "fünfzehn": 15, "zwanzig": 20, "dreißig": 30}
TAGESZEIT = {"früh": 8, "morgens": 8, "vormittag": 10, "vormittags": 10, "mittag": 12, "mittags": 12,
             "nachmittag": 15, "nachmittags": 15, "abend": 19, "abends": 19, "nacht": 22, "nachts": 22}

# Wörter, die für sich schon sagen: Hier geht man hin, das dauert.
TERMINWORT = re.compile(
    r"\b(fest|feier|party|geburtstag|hochzeit|termin|arzt|zahnarzt|\w*arzt|friseur|treffen|besprechung|sitzung|versammlung|"
    r"vorstandssitzung|training|tauchen|tauchgang|konzert|kino|essen mit|mittag mit|frühstück mit|besuch|urlaub|flug|"
    r"abholung|tüv|werkstatt|vorstellung|schulung|kurs|stammtisch|baustelle)\b", re.I)
FRAGEWORT = re.compile(r"^(wie|was|wann|warum|wieso|weshalb|wo|woher|wohin|wer|wem|wen|welche[rsnm]?|wieviel|wie viel|"
                       r"kannst du mir (sagen|erklären)|erklär|weißt du|stimmt es|gibt es|ist es|sind die|hat der|hat die)\b", re.I)
AUFTRAGSWORT = re.compile(r"^(bitte )?(such|finde|find|recherchier|vergleich|buch|bestell|schreib|erstell|bau|plane?|kümmer|prüf|"
                          r"sortier|räum|organisier|besorg|lade|übersetz|fass|mach mir|schau nach|sieh nach|kläre?)\w*\b", re.I)
LICHTWORT = re.compile(r"\b(licht|lichter|lampe|lampen|leuchte|beleuchtung|deckenlicht|deckenlampe|stehlampe)\b", re.I)
LICHT_AN = re.compile(r"\b(an|ein|anmachen|einschalten|anschalten|einmachen)\b", re.I)
LICHT_AUS = re.compile(r"\b(aus|ausmachen|ausschalten|abschalten|dunkel)\b", re.I)
ERINNERN = re.compile(r"^(bitte )?(erinner\w*( mich)?( bitte)?( daran)?|denk daran|nicht vergessen|merk dir)\b[ ,:]*", re.I)


@dataclass
class Absicht:
    art: str
    sicher: float                     # 0…1; unter 0,6 soll Stufe 2 entscheiden
    titel: str = ""
    wann: datetime | None = None
    bis: datetime | None = None
    licht: dict = field(default_factory=dict)   # {"aktion": "an|aus|hell", "ziel": "alle|<Name>", "wert": Prozent}
    grund: str = ""                   # ein Satz, warum – zum Anzeigen und für die Trefferzählung, nie der Wortlaut

    def kurz(self) -> str:
        """Kurzbestätigung für Uhr und Leiste."""
        if self.art == "licht":
            ziel = "" if self.licht.get("ziel") == "alle" else " " + self.licht["ziel"].title()
            if self.licht["aktion"] == "hell":
                return f"Licht{ziel} {self.licht['wert']} %"
            return f"Licht{ziel} {self.licht['aktion']}"
        if self.art in ("erinnerung", "termin") and self.wann:
            tag = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"][self.wann.weekday()]
            zeit = f"{self.wann.hour} Uhr" if self.wann.minute == 0 else f"{self.wann.hour}:{self.wann.minute:02d}"
            if self.bis and self.bis.date() == self.wann.date():
                bis = f"{self.bis.hour}" if self.bis.minute == 0 else f"{self.bis.hour}:{self.bis.minute:02d}"
                zeit = zeit.replace(" Uhr", "") + f" bis {bis} Uhr"
            return f"{tag} {zeit}: {self.titel}"
        if self.art == "auftrag":
            return "läuft"
        return self.titel


def _zahl(wort: str) -> int | None:
    return int(wort) if wort.isdigit() else ZAHLWORT.get(wort.lower())


def lies_zeit(text: str, jetzt: datetime) -> tuple[datetime | None, datetime | None, str, bool]:
    """Zeitangaben herauslesen. Ergebnis: (wann, bis, Rest ohne Zeitangaben, Uhrzeit genannt?)."""
    rest = " " + text + " "
    tag = None          # date
    uhr = None          # (Stunde, Minute)
    bis = None

    def weg(m):         # gefundene Stelle aus dem Rest nehmen
        nonlocal rest
        rest = rest[:m.start()] + " " + rest[m.end():]

    # in 20 Minuten / in zwei Stunden / in 3 Tagen
    m = re.search(r"\bin (\w+) (minuten?|min|stunden?|std|tage?n?|wochen?)\b", rest, re.I)
    if m and _zahl(m.group(1)) is not None:
        n, einheit = _zahl(m.group(1)), m.group(2).lower()
        weg(m)
        if einheit.startswith("min"):
            return jetzt + timedelta(minutes=n), None, rest.strip(), True
        if einheit.startswith(("stunde", "std")):
            return jetzt + timedelta(hours=n), None, rest.strip(), True
        tag = (jetzt + timedelta(days=n * (7 if einheit.startswith("woche") else 1))).date()

    # von 14 bis 16 Uhr / bis 22 Uhr
    m = re.search(r"\b(?:von )?(\d{1,2})(?:[:.](\d{2}))? ?(?:uhr )?bis (\d{1,2})(?:[:.](\d{2}))? ?uhr\b", rest, re.I)
    if m:
        uhr = (int(m.group(1)), int(m.group(2) or 0))
        bis = (int(m.group(3)), int(m.group(4) or 0))
        weg(m)
    if uhr is None:
        m = re.search(r"\b(?:um |ab |gegen )?(\d{1,2})[:.](\d{2})(?: ?uhr)?\b(?!\.)", rest, re.I) or \
            re.search(r"\b(?:um |ab |gegen )?(\d{1,2}) ?uhr(?: (\d{1,2}))?\b", rest, re.I)
        if m and int(m.group(1)) < 24 and int(m.group(2) or 0) < 60:
            uhr = (int(m.group(1)), int(m.group(2) or 0))
            weg(m)
    if uhr is None:
        m = re.search(r"\b(?:um )?halb (\w+)\b", rest, re.I)
        if m and _zahl(m.group(1)):
            h = _zahl(m.group(1)) - 1
            uhr = (h + 12 if h < 7 else h, 30)       # „halb sechs“ meint im Alltag meist 17:30
            weg(m)

    # um neun / um drei Uhr / gegen 17 (ohne „Uhr“)
    if uhr is None:
        for m in re.finditer(r"\b(?:um|gegen) (\w+)\b(?![.,:]\d| ?(?:euro|prozent|%|grad|min|stunde|std|tag|woche|mal\b|meter|kilo))(?: uhr\b)?", rest, re.I):
            h = _zahl(m.group(1))
            if h is None or not 0 <= h < 24 or m.group(1).lower() in ("ein", "eine", "einer"):
                continue
            # Ohne „Uhr“ ist „um 2 Personen“ eine Menge: ein großes Wort danach zählt nur, wenn direkt vor „um“ der Tag steht
            danach = rest[m.end():].lstrip()
            if not m.group(0).lower().endswith("uhr") and danach[:1].isupper() \
                    and not re.search(r"(heute|morgen|früh|abend|mittag|tag|woch)\s*$", rest[:m.start()], re.I):
                continue
            if re.match(r"(cent|personen|leute|stück)\b", danach, re.I):
                continue
            if not m.group(1).isdigit() and 1 <= h < 7:
                h += 12                                 # „um drei“ meint im Alltag 15 Uhr
            uhr = (h, 0)
            weg(m)
            break

    # „um acht Uhr abends“, „um fünf Uhr morgens“: die Tageszeit entscheidet über Vor- oder Nachmittag
    if uhr is not None:
        m = re.search(r"\b(abends|nachmittags|nachts|morgens|vormittags|(?<=heute )(?:abend|nachmittag)|(?<=morgen )(?:abend|nachmittag|früh))\b", rest, re.I)
        if m:
            wort, h = m.group(1).lower(), uhr[0]
            if wort.startswith(("abend", "nachmittag")) and h < 12:
                h += 12
            elif wort.startswith(("morgens", "vormittag", "früh")) and h >= 13:
                h -= 12
            elif wort == "nachts":
                h = h - 12 if 13 <= h <= 17 else (h + 12 if 8 <= h < 12 else h)
            uhr = (h, uhr[1])
            weg(m)

    # heute / morgen / übermorgen
    for wort, plus in (("übermorgen", 2), ("morgen", 1), ("heute", 0)):
        m = re.search(rf"\b{wort}\b", rest, re.I)
        if m and tag is None:
            if wort == "morgen" and re.search(r"\bmorgen früh\b", rest, re.I):
                m = re.search(r"\bmorgen früh\b", rest, re.I)
                uhr = uhr or (8, 0)
            tag = (jetzt + timedelta(days=plus)).date()
            weg(m)
    # am 12.12. / 12.12.2026 / am 3. Januar
    if tag is None:
        m = re.search(r"\b(?:am )?(\d{1,2})\.(\d{1,2})\.(\d{4})?", rest)
        if m and 1 <= int(m.group(2)) <= 12 and 1 <= int(m.group(1)) <= 31:
            jahr = int(m.group(3) or jetzt.year)
            try:
                tag = datetime(jahr, int(m.group(2)), int(m.group(1))).date()
                if not m.group(3) and tag < jetzt.date():
                    tag = tag.replace(year=jahr + 1)
                weg(m)
            except ValueError:
                tag = None
    if tag is None:
        m = re.search(r"\b(?:am )?(\d{1,2})\. (" + "|".join(MONATE) + r")\b", rest, re.I)
        if m:
            try:
                tag = datetime(jetzt.year, MONATE[m.group(2).lower()], int(m.group(1))).date()
                if tag < jetzt.date():
                    tag = tag.replace(year=jetzt.year + 1)
                weg(m)
            except ValueError:
                tag = None
    # Freitag / am Fr / nächsten Montag
    if tag is None:
        m = re.search(r"\b(?:am |an |diesen |kommenden |(nächste[nr]? ))?(" + "|".join(sorted(WOCHENTAGE, key=len, reverse=True)) + r")\b\.?", rest, re.I)
        if m:
            ziel = WOCHENTAGE[m.group(2).lower()]
            ab = (ziel - jetzt.weekday()) % 7
            if ab == 0 and (uhr is None or uhr <= (jetzt.hour, jetzt.minute)):
                ab = 7                                  # „Freitag“ am Freitagabend meint den nächsten
            if m.group(1) and ab < 7 and ziel <= jetzt.weekday():
                pass                                    # „nächsten Montag“ am Mittwoch: der kommende Montag
            tag = (jetzt + timedelta(days=ab)).date()
            weg(m)
    # abends / nachmittags, wenn keine Uhrzeit genannt ist
    genau = uhr is not None
    if uhr is None:
        m = re.search(r"\b(?:am |heute |morgen )?(" + "|".join(TAGESZEIT) + r")\b", rest, re.I)
        if m and (tag is not None or m.group(1).lower() not in ("mittag", "früh")):
            uhr = (TAGESZEIT[m.group(1).lower()], 0)
            weg(m)

    if tag is None and uhr is None:
        return None, None, text.strip(), False
    if tag is None:
        tag = jetzt.date()
        if uhr <= (jetzt.hour, jetzt.minute):           # Uhrzeit schon vorbei: morgen
            tag = (jetzt + timedelta(days=1)).date()
    if uhr is None:
        uhr = (9, 0)                                    # nur ein Tag genannt: morgens erinnern
    wann = datetime(tag.year, tag.month, tag.day, uhr[0], uhr[1])
    ende = datetime(tag.year, tag.month, tag.day, bis[0], bis[1]) if bis and bis[0] < 24 else None
    if ende and ende <= wann:
        ende += timedelta(days=1)
    return wann, ende, re.sub(r"\s+", " ", rest).strip(" ,.:;-"), genau


# So sagt man zu den Räumen auch
RAUMWORT = {"esszimmer": "essen", "essbereich": "essen", "wohnzimmer": "wohnen", "schlafzimmer": "schlafen", "küchen": "küche"}
# Hier wird nicht sofort geschaltet: Ausnahmen, spätere Zeiten, Arbeiten an der Lampe
NICHT_SOFORT = re.compile(
    r"\b(außer|ausser|bis auf|ohne|morgen|übermorgen|später|nachher|montags?|dienstags?|mittwochs?|donnerstags?|freitags?|samstags?|sonntags?|"
    r"um (\d|ein|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf|halb|viertel)\w*|in \w+ (minuten?|stunden?)|\d{1,2} ?uhr|"
    r"montier\w*|installier\w*|bestell\w*|kauf\w*|reparier\w*|wechsel\w*|tausch\w*|besorg\w*)\b")
# Fragen schalten nichts – „Kannst du das Licht ausmachen?“ ist dagegen eine Bitte
LICHTFRAGE = re.compile(r"^(wie|was|wann|warum|wieso|weshalb|wo|wer|welche[rsnm]?|ist|sind|brennt|brennen|läuft|habe? ich|hab ich|steht|weißt du)\b")


def _raeume_trennen(t: str, lampen: list[str]) -> str:
    """„Esszimmerlicht“ → „essen licht“. Alltagsnamen werden nur ersetzt, wenn im Satz auch von Licht die Rede ist."""
    namen = {n.lower() for n in lampen}

    def trenne(m):
        vorn = m.group(1)
        for kandidat in (vorn, vorn.rstrip("-"), vorn.rstrip("-s")):
            ziel = RAUMWORT.get(kandidat, kandidat)
            if ziel in namen:
                return f"{ziel} {m.group(2)}"
        return m.group(0)

    t = re.sub(r"\b([\wäöüß-]{3,}?)(licht|lichter|lampe|lampen|beleuchtung)\b", trenne, t)
    if LICHTWORT.search(t):
        for wort, ziel in RAUMWORT.items():
            if ziel in namen:
                t = re.sub(rf"\b{wort}\b", ziel, t)
    return t


def _licht(text: str, lampen: list[str]) -> Absicht | None:
    t = _raeume_trennen(text.lower().strip(" .!"), lampen)
    if NICHT_SOFORT.search(t) or LICHTFRAGE.match(t):
        return None
    ziel = next((n for n in sorted(lampen, key=len, reverse=True) if re.search(rf"\b{re.escape(n.lower())}\b", t)), None)
    hat_licht = bool(LICHTWORT.search(t))
    if not hat_licht and ziel is None and not re.fullmatch(r"(mach |bitte )*(alles|alle) (aus|an)( bitte)?", t):
        return None
    m = re.search(r"\b(\d{1,3}) ?(%|prozent)", t)
    if m and (hat_licht or ziel):
        return Absicht("licht", 0.95, licht={"aktion": "hell", "ziel": ziel or "alle", "wert": max(1, min(100, int(m.group(1))))}, grund="Licht mit Prozent")
    if re.search(r"\b(heller|dunkler|dimm\w*)\b", t) and (hat_licht or ziel):
        wert = 30 if re.search(r"\b(dunkler|dimm\w*)\b", t) else 100
        return Absicht("licht", 0.85, licht={"aktion": "hell", "ziel": ziel or "alle", "wert": wert}, grund="Licht heller oder dunkler")
    aus, an = LICHT_AUS.search(t), LICHT_AN.search(t)
    if aus and not an or (aus and an and aus.start() > an.start()):
        return Absicht("licht", 0.97, licht={"aktion": "aus", "ziel": ziel or "alle"}, grund="Licht aus")
    if an:
        return Absicht("licht", 0.97, licht={"aktion": "an", "ziel": ziel or "alle"}, grund="Licht an")
    return None


def _ist_taetigkeit(rest: str) -> bool:
    """Endet der Satz auf ein kleingeschriebenes Tuwort (gießen, anrufen, abholen)?"""
    woerter = rest.split()
    if not woerter:
        return False
    letztes = woerter[-1].strip(".!,")
    return letztes[:1].islower() and bool(re.fullmatch(r"\w{3,}(en|ern|eln|tun)", letztes))


def erkenne(text: str, jetzt: datetime | None = None, lampen: list[str] | None = None) -> Absicht:
    """Eingabe einordnen. `lampen` = bekannte Lampen- und Raumnamen."""
    jetzt = jetzt or datetime.now()
    roh = re.sub(r"\s+", " ", text).strip()
    if not roh:
        return Absicht("unklar", 0.0, grund="leer")

    licht = _licht(roh, lampen or [])
    if licht and not ERINNERN.match(roh):
        return licht

    ausdruecklich = bool(ERINNERN.match(roh))
    kern = ERINNERN.sub("", roh) if ausdruecklich else roh
    kern = re.sub(r"^(dass ich|an|ans|daran,? dass ich) ", "", kern, flags=re.I)
    wann, bis, rest, genau = lies_zeit(kern, jetzt)
    rest = re.sub(r"^(um|am|an|dass ich|zu) ", "", rest, flags=re.I).strip()
    titel = rest[:1].upper() + rest[1:] if rest else ""

    if ausdruecklich:
        return Absicht("erinnerung", 0.97 if wann else 0.8, titel=titel, wann=wann, grund="ausdrücklich: erinnere mich")

    if roh.endswith("?") or FRAGEWORT.match(roh):
        return Absicht("frage", 0.9 if roh.endswith("?") or wann is None else 0.7, titel=roh, grund="Fragewort oder Fragezeichen")

    if wann:
        if bis or TERMINWORT.search(rest):
            return Absicht("termin", 0.92, titel=titel, wann=wann, bis=bis or wann + timedelta(hours=1), grund="man geht hin oder es dauert")
        if _ist_taetigkeit(rest):
            return Absicht("erinnerung", 0.9, titel=titel, wann=wann, grund="etwas zu tun")
        if AUFTRAGSWORT.match(rest):
            return Absicht("erinnerung", 0.65, titel=titel, wann=wann, grund="Befehl mit Zeit")
        if re.search(r"\b(bei|im|in der|beim|mit) [A-ZÄÖÜ]", rest):
            return Absicht("termin", 0.75, titel=titel, wann=wann, bis=wann + timedelta(hours=1), grund="mit Ort oder Person")
        # Zeit und ein Hauptwort, sonst nichts: eher Termin, aber Stufe 2 soll bestätigen
        return Absicht("termin" if genau else "erinnerung", 0.55, titel=titel, wann=wann,
                       bis=wann + timedelta(hours=1) if genau else None, grund="Zeit mit Stichwort, unsicher")

    if AUFTRAGSWORT.match(roh):
        return Absicht("auftrag", 0.85, titel=roh, grund="Arbeitsbefehl ohne Zeit")
    return Absicht("unklar", 0.3, titel=roh, grund="keine Regel passt")
