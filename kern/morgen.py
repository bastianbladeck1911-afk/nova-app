"""„Guten Morgen“: der Überblick auf Zuruf. Kommt ohne Claude aus, antwortet sofort und kostet nichts.

Was Nova nicht weiß, sagt sie: Kalender und Erinnerungen gelten nur, wenn das iPhone sie seit gestern geliefert hat.
"""
from __future__ import annotations

import re
from datetime import datetime, timedelta

RUF = re.compile(r"^\s*(guten morgen|moin( moin)?|morgenüberblick)([ ,]+nova)?\s*[.!]*\s*$", re.I)


def ist_ruf(text: str) -> bool:
    return bool(RUF.match(text))


def _frisch(stand, jetzt: datetime) -> bool:
    return str(stand or "")[:10] >= (jetzt - timedelta(days=1)).date().isoformat()


def ueberblick(start: dict | None, raeume: list, auftraege: list, jetzt: datetime) -> str:
    start = start or {}
    heute = jetzt.date().isoformat()
    zeilen = ["Guten Morgen."]
    w = start.get("wetter")
    try:
        regen = f", Regenrisiko {w['regen']} %" if int(w.get("regen") or 0) >= 30 else ""
        zeilen.append(f"Wetter in {w['ort']}: jetzt {w['jetzt']} °C, {w['lage']}, heute {w['min']} bis {w['max']} °C{regen}.")
    except (KeyError, TypeError, ValueError, AttributeError):
        pass
    if _frisch(start.get("kalender_zeit"), jetzt):
        termine = sorted((t for t in start.get("alle_termine") or [] if str(t.get("beginn", ""))[:10] <= heute), key=lambda t: str(t.get("beginn", "")))
        if termine:
            zeilen.append("\nHeute:\n" + "\n".join(
                f"• {'ganztags' if t.get('ganztags') or str(t.get('beginn', ''))[:10] < heute else str(t.get('beginn', ''))[11:16]} {t.get('titel') or 'Termin'}"
                for t in termine[:6]))
        else:
            zeilen.append("\nKeine Termine heute.")
    else:
        zeilen.append("\nDeinen Kalender sehe ich gerade nicht.")
    if _frisch(start.get("erinnerungen_zeit"), jetzt):
        faellig = [e for e in start.get("erinnerungen") or [] if e.get("faellig") and str(e["faellig"])[:10] <= heute]
        if faellig:
            zeilen.append("\nFällig:\n" + "\n".join(f"• {e.get('titel') or 'Erinnerung'}" for e in faellig[:6]))
    an = []
    for r in raeume:
        lampen = [g for g in r.get("geraete") or [] if g.get("art") in ("light", "gruppe") and g.get("an")]
        if lampen:
            an.append(str(r.get("name")))
    zeilen.append("\nZu Hause brennt noch Licht: " + ", ".join(an) + "." if an else "\nZu Hause ist alles Licht aus.")
    nachts = [a for a in auftraege if a.get("status") == "erledigt" and str(a.get("ende") or "")[:10] == heute]
    offen = [a for a in auftraege if a.get("status") == "wartet"]
    if nachts:
        zeilen.append(f"{len(nachts)} {'Aufträge' if len(nachts) > 1 else 'Auftrag'} seit Mitternacht erledigt.")
    if offen:
        zeilen.append(f"{len(offen)} {'Rückfragen warten' if len(offen) > 1 else 'Rückfrage wartet'} auf dich.")
    return "\n".join(zeilen)
