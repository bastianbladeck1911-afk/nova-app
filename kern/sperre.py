"""Die Sperre: die einzige Stelle, die entscheidet, ob ein Gerät geschaltet werden darf. Grundsatz: im Zweifel gesperrt.

Feste Regel: Die Steckdose, an der der Nova-Server hängt, wird nie geschaltet – auch nicht indirekt über Gruppen oder Szenen.
Ein Schaltbefehl geht nur durch, wenn ALLES stimmt:
  · Die Kennung steht in der festen Liste erlaubter Geräte (dem Lageplan des Zuhauses) – alles andere wird nie geschaltet.
  · Kein Pflichtfeld fehlt; ein fehlendes Feld heißt abgelehnt.
  · Die Geräteart ist bekannt, und die Aktion ist für diese Art erlaubt.
  · Weder Kennung noch Name klingen nach dem Nova-Server, und die Kennung steht nicht auf der Sperrliste.
  · Bei Gruppen und Szenen gilt das für jedes Mitglied; sind die Mitglieder unbekannt, ist die Gruppe gesperrt.
    Mitglieder müssen dimmbare Lampen sein – ein Zwischenstecker, der sich als Lampe ausgibt, sperrt die ganze Gruppe.
Steckdosen und Schalter dürfen bewusst schaltbar sein – die des Nova-Servers nie. Solange die Steckdose des Nova-Servers
nicht namentlich auf der Sperrliste steht, wird deshalb überhaupt keine Steckdose geschaltet.
"""
from __future__ import annotations

import re

# Klingt nach dem Nova-Server: nie schalten, egal welche Geräteart
SERVER_MUSTER = re.compile(r"server|mini.?pc|nova|rechner|nuc\b", re.I)

# Was mit welcher Geräteart erlaubt ist. Unbekannte Arten fehlen mit Absicht.
AKTIONEN = {
    "light": {"an", "aus", "helligkeit", "farbe", "farbtemperatur"},
    "gruppe": {"an", "aus", "helligkeit", "farbe", "farbtemperatur"},
    "switch": {"an", "aus"},
    "fan": {"an", "aus"},
    "cover": {"an", "aus"},
    "vacuum": {"an", "aus"},
    "media_player": {"an", "aus", "quelle", "lauter", "leiser", "stumm", "pause", "weiter", "lautstaerke"},
    "scene": {"an"},
}
KENNUNG = re.compile(r"[a-z_]+\.[a-z0-9_]+")


class Gesperrt(Exception):
    """Dieser Befehl darf nie ausgeführt werden."""


def klingt_nach_server(*texte: object) -> bool:
    return any(isinstance(t, str) and SERVER_MUSTER.search(t) for t in texte)


class Sperre:
    def __init__(self, erlaubt: dict[str, dict], sperrliste: set[str] | frozenset[str] = frozenset()):
        """`erlaubt`: Kennung → {"name": …, "mitglieder": [...] (nur bei Gruppen und Szenen)}. Pflicht – ohne Liste geht nichts."""
        if not isinstance(erlaubt, dict):
            raise TypeError("Die Liste erlaubter Geräte fehlt")
        self._erlaubt = erlaubt
        self._sperrliste = frozenset(s.lower() for s in sperrliste if isinstance(s, str) and s)

    def _einzeln(self, kennung: object, name: object) -> None:
        if not isinstance(kennung, str) or not KENNUNG.fullmatch(kennung):
            raise Gesperrt("Kennung fehlt oder ist ungültig")
        if not isinstance(name, str) or not name.strip():
            raise Gesperrt("Name fehlt")
        if kennung.lower() in self._sperrliste:
            raise Gesperrt("steht auf der Sperrliste")
        if klingt_nach_server(kennung, name):
            raise Gesperrt("gehört zum Nova-Server")

    def pruefe(self, kennung: object, aktion: object) -> str:
        """Gibt die Geräteart zurück oder wirft Gesperrt."""
        if not isinstance(kennung, str) or kennung not in self._erlaubt:
            raise Gesperrt("steht nicht in der Liste erlaubter Geräte")
        eintrag = self._erlaubt[kennung]
        if not isinstance(eintrag, dict):
            raise Gesperrt("Eintrag unvollständig")
        self._einzeln(kennung, eintrag.get("name"))
        art = kennung.split(".", 1)[0]
        if art not in AKTIONEN:
            raise Gesperrt("unbekannte Geräteart")
        if not isinstance(aktion, str) or aktion not in AKTIONEN[art]:
            raise Gesperrt("Aktion für diese Geräteart nicht erlaubt")
        if art == "switch" and not self._sperrliste:
            raise Gesperrt("Die Steckdose des Nova-Servers ist noch nicht benannt – bis dahin schalte ich keine Steckdose")
        if art in ("gruppe", "scene") or "mitglieder" in eintrag:   # auch eine „Lampe“, die in Wahrheit eine Gruppe ist
            mitglieder = eintrag.get("mitglieder")
            if not isinstance(mitglieder, list) or not mitglieder:
                raise Gesperrt("Mitglieder unbekannt")
            for m in mitglieder:
                if not isinstance(m, dict):
                    raise Gesperrt("Mitglied unvollständig")
                self._einzeln(m.get("kennung"), m.get("name"))
                if str(m.get("kennung")).split(".", 1)[0] != "light":
                    raise Gesperrt("Mitglied ist keine Lampe")
                if m.get("dimmbar") is not True:
                    raise Gesperrt("Mitglied ist nicht als dimmbare Lampe bekannt")
        return art

    def darf(self, kennung: object, aktion: object) -> bool:
        try:
            self.pruefe(kennung, aktion)
            return True
        except Gesperrt:
            return False
