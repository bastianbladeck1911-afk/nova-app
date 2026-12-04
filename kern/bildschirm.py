"""„Öffne meinen Trading-Bot auf dem Mini-PC“: Das beantwortet die Nova Bühne am Bildschirm – ohne Claude, ohne Auftrag."""
import re

TRADING = r"\btrading[ -]?(lab|bot|bots)?\b"
AUF = re.compile(r"\b(öffne|öffnen|zeig|zeige|zeigen|anzeigen)\b")
ZU = re.compile(r"\b(schließ|schließe|schließen|ausblenden|blende)\b")
SCHIRM = re.compile(r"\b(mini[ -]?pc|bildschirm|monitor|bühne|nova[ -]server|rechner)\b")
ARBEIT = re.compile(r"\b(baue|bau|änder\w*|verbesser\w*|erstell\w*|programmier\w*|prüf\w*|analysier\w*|warum|wenn)\b")


def ruf(text: str):
    t = " ".join(text.lower().split())
    if len(t.split()) > 14 or ARBEIT.search(t) or not re.search(TRADING, t):
        return None
    if ZU.search(t):
        return "auftraege"
    if not AUF.search(t):
        return None
    return "lab" if SCHIRM.search(t) else "app"      # ohne „am Mini-PC“ bleibt alles in der App


def zeige(nova, ansicht: str, protokoll=lambda *a: None) -> dict:
    if ansicht == "app":
        return {"art": "bildschirm", "sicher": 1.0, "kurz": "Dein Trading Lab ist hier in der App: unten auf „Projekte“, dann „Trading Lab“.", "grund": "App"}
    try:
        ok = nova("POST", "/api/buehne?ansicht=" + ansicht, {}, warten=8)[0] == 200
    except OSError:
        ok = False
    protokoll("bildschirm:", ansicht, "ok" if ok else "fehlgeschlagen")
    if not ok:
        kurz = "Den Bildschirm am Mini-PC erreiche ich gerade nicht. Dein Trading Lab findest du hier unter „Projekte“."
    elif ansicht == "lab":
        kurz = "Dein Trading Lab ist auf dem Mini-PC offen. Hier findest du es unter „Projekte“."
    else:
        kurz = "Ich habe das Trading Lab auf dem Mini-PC geschlossen."
    return {"art": "bildschirm", "sicher": 1.0, "kurz": kurz, "grund": "Bühne"}
