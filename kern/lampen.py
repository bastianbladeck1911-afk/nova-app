"""Lampenliste mit harter Sperre. Grundsatz: im Zweifel gesperrt.

Feste Regel: Die Steckdose, an der der Nova-Server hängt, wird nie geschaltet – auch nicht indirekt.
Darum kennt der Kern überhaupt nur Lampen, und ein Gerät muss ALLES erfüllen, um eine Lampe zu sein:
  · Es steht auf der festen Liste erlaubter Kennungen. Was dort nicht steht, wird nie geschaltet.
  · Kein Pflichtfeld fehlt. Ein fehlendes Feld heißt abgelehnt – es gibt keine Vorgabewerte.
  · Hue: die Art steht auf der Positivliste bekannter Lampentypen (Stecker stehen nicht darauf).
  · HA: Kennung beginnt mit „light.“, Bereich ist light, dimmbar, keine Gruppe, nicht über einen Schaltaktor,
    und die Plattform steht auf der Positivliste.
  · Name und Kennung enthalten kein Steckerwort und stehen nicht auf der Sperrliste.
  · „Alles aus“ und Szenen werden in Einzelbefehle für erlaubte Lampen zerlegt. Gruppen- und Szenenaufrufe gibt es nicht.
"""
from __future__ import annotations

from dataclasses import dataclass

# Hue: nur diese Gerätearten sind Lampen. „plug“ und alles Unbekannte fehlen mit Absicht.
HUE_LAMPENARTEN = frozenset({
    "classic_bulb", "sultan_bulb", "flood_bulb", "spot_bulb", "candle_bulb", "luster_bulb", "vintage_bulb", "edison_bulb",
    "globe_bulb", "small_globe_bulb", "large_globe_bulb", "ellipse_bulb", "triangle_bulb",
    "pendant_round", "pendant_long", "pendant_spot", "ceiling_round", "ceiling_square", "ceiling_horizontal", "ceiling_tube",
    "floor_shade", "floor_lantern", "table_shade", "table_wash", "wall_lantern", "wall_shade", "wall_spot", "wall_washer",
    "recessed_ceiling", "recessed_floor", "single_spot", "double_spot",
    "hue_go", "hue_lightstrip", "hue_lightstrip_tv", "hue_lightstrip_pc", "hue_iris", "hue_bloom", "hue_play", "hue_signe",
    "hue_tube", "hue_centris", "bollard", "ground_spot", "string_light", "string_globe",
})
# HA: nur Lampen dieser Plattformen. Schaltaktoren als Licht (switch_as_x), Gruppen und Vorlagen fehlen mit Absicht.
HA_PLATTFORMEN = frozenset({"hue"})
STECKER_WOERTER = ("steckdose", "stecker", "plug", "outlet", "socket", "switch", "schalter", "aktor", "relais",
                   "server", "mini-pc", "minipc", "nova", "gruppe", "group")
ERLAUBTE_AKTIONEN = {"an", "aus", "hell", "farbe"}


class Gesperrt(Exception):
    """Dieser Befehl darf nie ausgeführt werden."""


@dataclass(frozen=True)
class Lampe:
    kennung: str
    name: str
    raum: str = ""
    herkunft: str = "hue"


@dataclass(frozen=True)
class Befehl:
    kennung: str
    aktion: str             # an | aus | hell | farbe
    wert: int | None = None


def _text(geraet: dict, feld: str) -> str | None:
    """Pflichtfeld als Text – oder None, wenn es fehlt, leer ist oder kein Text ist."""
    wert = geraet.get(feld)
    return wert if isinstance(wert, str) and wert.strip() else None


def ist_lampe(geraet: dict, erlaubt: frozenset[str], sperrliste: frozenset[str] = frozenset()) -> bool:
    """Darf dieses Gerät in die Lampenliste? Jede Unklarheit und jedes fehlende Feld heißt nein."""
    if not isinstance(geraet, dict):
        return False
    kennung, name, herkunft = _text(geraet, "kennung"), _text(geraet, "name"), _text(geraet, "herkunft")
    if kennung is None or name is None or herkunft is None:
        return False
    if kennung not in erlaubt:                      # feste Liste: was nicht daraufsteht, wird nie geschaltet
        return False
    if herkunft == "hue":
        art = _text(geraet, "art")
        if art is None or art.lower() not in HUE_LAMPENARTEN:
            return False
        if geraet.get("gruppe") is not False:       # Räume, Zonen, grouped_light
            return False
    elif herkunft == "ha":
        if not kennung.startswith("light.") or _text(geraet, "bereich") != "light":
            return False
        if geraet.get("gruppe") is not False or geraet.get("mitglieder"):
            return False
        if geraet.get("dimmbar") is not True:       # nur an/aus = Stecker oder Schaltaktor
            return False
        plattform = _text(geraet, "plattform")
        if plattform is None or plattform.lower() not in HA_PLATTFORMEN:
            return False
    else:
        return False
    klein = (name + " " + kennung).lower()
    if any(w in klein for w in STECKER_WOERTER):
        return False
    for s in sperrliste:
        if s and s.lower() in klein:
            return False
    return True


class Lampenliste:
    """Die einzige Stelle, die Schaltbefehle erzeugt."""

    def __init__(self, geraete: list[dict], erlaubt: frozenset[str] | set[str], sperrliste: frozenset[str] | set[str] = frozenset()):
        """`erlaubt` ist Pflicht: die feste Liste der Kennungen, die überhaupt geschaltet werden dürfen."""
        self._erlaubt = frozenset(erlaubt)
        self._sperre = frozenset(sperrliste)
        self._lampen = {}
        for g in geraete:
            if ist_lampe(g, self._erlaubt, self._sperre):
                self._lampen[g["kennung"]] = Lampe(g["kennung"], g["name"], g.get("raum") if isinstance(g.get("raum"), str) else "", g["herkunft"])

    @property
    def lampen(self) -> list[Lampe]:
        return list(self._lampen.values())

    def namen(self) -> list[str]:
        """Für die Absichtserkennung: Lampen- und Raumnamen."""
        return sorted({l.name for l in self.lampen} | {l.raum for l in self.lampen if l.raum})

    def befehl(self, kennung: str, aktion: str, wert: int | None = None) -> Befehl:
        if aktion not in ERLAUBTE_AKTIONEN:
            raise Gesperrt("unbekannte Aktion")
        if kennung not in self._lampen:
            raise Gesperrt("kein erlaubtes Licht")
        if aktion == "hell":
            wert = max(1, min(100, int(wert if wert is not None else 100)))
        return Befehl(kennung, aktion, wert)

    def fuer_ziel(self, ziel: str, aktion: str, wert: int | None = None) -> list[Befehl]:
        """„alle“, ein Raum oder ein Lampenname → Einzelbefehle. Nie ein Gruppen- oder Szenenaufruf."""
        z = ziel.lower()
        treffer = [l for l in self.lampen if z == "alle" or z == l.name.lower() or z == l.raum.lower()]
        return [self.befehl(l.kennung, aktion, wert) for l in treffer]

    def szene(self, helligkeit: dict[str, int]) -> list[Befehl]:
        """Eigene Szene: genannte Lampen auf ihren Wert, alle anderen erlaubten aus."""
        aus = []
        for l in self.lampen:
            if l.kennung in helligkeit:
                aus.append(self.befehl(l.kennung, "hell", helligkeit[l.kennung]))
            else:
                aus.append(self.befehl(l.kennung, "aus"))
        for k in helligkeit:
            if k not in self._lampen:
                raise Gesperrt("Szene enthält ein gesperrtes oder unbekanntes Gerät")
        return aus
