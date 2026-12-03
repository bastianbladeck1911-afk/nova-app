"""Fragen nach der Temperatur drinnen beantwortet der Kern selbst aus dem Zuhause – sofort und ohne KI."""
from __future__ import annotations

import re

FRAGE = re.compile(r"\b(wie (warm|kalt)|temperatur|wie ?viel grad)\b", re.I)
# Draußen, Vorhersage und Geräte sind keine Frage an die Raumfühler
ANDERES = re.compile(r"\b(drau(ß|ss)en|wetter|morgen|übermorgen|wochenende|wasser|ofen|backofen|kühlschrank|see|meer)\b", re.I)
DRINNEN = re.compile(r"\b(drinnen|zuhause|zu hause|daheim|wohnung|bei mir)\b", re.I)
WEITERE = {"schlafen": "schlafzimmer", "wohnen": "wohnzimmer", "essen": "esszimmer", "baden": "badezimmer", "bad": "badezimmer"}


def lies(wert) -> float | None:
    """Der Nova-Dienst liefert die Temperatur als Text („20,8 °C“), die App erwartet eine Zahl."""
    if isinstance(wert, (int, float)) and not isinstance(wert, bool):
        return float(wert)
    m = re.fullmatch(r"\s*(-?\d+(?:[.,]\d+)?)\s*(?:°\s*C)?\s*", wert) if isinstance(wert, str) else None
    return float(m.group(1).replace(",", ".")) if m else None


def _grad(t: float) -> str:
    return f"{t:.1f}".replace(".", ",") + " °C"


def antwort(text: str, raeume: list) -> str | None:
    """Antworttext, oder None: dann ist die Frage nichts für den Kern."""
    if not FRAGE.search(text) or ANDERES.search(text):
        return None
    werte = [(r["name"], t) for r in raeume if (t := lies(r.get("temperatur"))) is not None]
    alle = ", ".join(f"{n} {_grad(t)}" for n, t in werte)
    for r in raeume:
        name = str(r.get("name") or "")
        namen = [name.lower()] + ([WEITERE[name.lower()]] if name.lower() in WEITERE else [])
        if name and any(re.search(rf"\b(im|in der|in dem|beim|{'temperatur'}) {re.escape(n)}\b", text, re.I) for n in namen):
            treffer = next((t for n, t in werte if n == name), None)
            if treffer is not None:
                return f"Im Raum {name} sind es {_grad(treffer)}."
            return f"Für den Raum {name} habe ich keinen Temperaturfühler." + (f" Gemessen wird: {alle}." if alle else "")
    if DRINNEN.search(text) and werte:
        return f"Drinnen: {alle}."
    return None
