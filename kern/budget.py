"""Kostenwächter für die Claude-API: harte Grenzen, bevor ein Aufruf hinausgeht.

Basti 03.12.2026: Aus dem Aktionsguthaben (100 $) darf Nova je Guthabenzeitraum 80 $ nutzen, bei 40 $ wird gewarnt.
Das Guthaben läuft am 24.12.2026 um 15:41 ab. Ab dann Pause; ab dem Folgetag prüft Nova mit einer winzigen Testfrage,
ob wieder Guthaben da ist. Klappt sie, beginnt ein neuer Zeitraum bei null. Ob und wann neues Guthaben kommt, ist nicht
belegt – lehnt Anthropic ab, pausiert Nova wieder. Gebucht wird in Dollar (die Feldnamen `_eur` stammen von früher).
Der Kern ruft die API nur über `reserviere()` → Aufruf → `rechne_ab()`. Ohne hinterlegten Zugang ist die API ganz aus.
"""
from __future__ import annotations

import calendar, json, os, threading
from datetime import datetime, timedelta
from pathlib import Path

GESAMT_EUR = 960.0
MONAT_EUR = 80.0                    # Grenze je Guthabenzeitraum
WARNUNG_EUR = 40.0
ERSTER_ABLAUF = datetime(2026, 12, 24, 15, 41)
PRUEF_ABSTAND = timedelta(hours=6)


def _monat_weiter(d: datetime) -> datetime:
    jahr, monat = (d.year + 1, 1) if d.month == 12 else (d.year, d.month + 1)
    return d.replace(year=jahr, month=monat, day=min(d.day, calendar.monthrange(jahr, monat)[1]))


def _zeit(text) -> datetime | None:
    try:
        return datetime.fromisoformat(text)
    except (TypeError, ValueError):
        return None


class Budget:
    def __init__(self, datei: Path, gesamt: float = GESAMT_EUR, grenze: float = MONAT_EUR, zugang_vorhanden: bool = False,
                 ablauf: datetime = ERSTER_ABLAUF):
        self.datei, self.gesamt, self.grenze, self.zugang = datei, gesamt, grenze, zugang_vorhanden
        self.schloss = threading.Lock()
        self.kaputt = False
        try:
            try:
                alt = json.loads(datei.read_text(encoding="utf-8"))
            except FileNotFoundError:
                alt = {}
            self.daten = self._lies(alt, ablauf)
        except (OSError, ValueError, TypeError, AttributeError):
            alt, self.kaputt = {}, True                      # unlesbarer oder unsinniger Zähler: lieber nichts ausgeben
            self.daten = self._lies(alt, ablauf)

    @staticmethod
    def _lies(alt, ablauf) -> dict:
        return {"gesamt": float(alt.get("gesamt", 0.0)), "aufrufe": int(alt.get("aufrufe", 0)),
                      "verbraucht": float(alt.get("verbraucht", 0.0)), "ablauf": alt.get("ablauf") or ablauf.isoformat(),
                      "gewarnt": bool(alt.get("gewarnt")), "pause_bis": alt.get("pause_bis"), "pause_grund": alt.get("pause_grund"),
                      "geprueft": alt.get("geprueft")}

    def _speichere(self) -> bool:
        try:
            neu = self.datei.with_name(self.datei.name + ".neu")
            neu.write_text(json.dumps(self.daten), encoding="utf-8")
            os.replace(neu, self.datei)
            return True
        except OSError:
            return False

    def _abgelaufen(self, jetzt: datetime) -> bool:
        return jetzt >= (_zeit(self.daten["ablauf"]) or ERSTER_ABLAUF)

    def reserviere(self, geschaetzt: float, jetzt: datetime | None = None, pruefung: bool = False) -> bool:
        """Vor jedem Aufruf: bucht die Schätzung sofort. Nein bei Grenze, Ablauf, Pause oder wenn nicht gespeichert werden kann."""
        jetzt = jetzt or datetime.now()
        if not self.zugang or self.kaputt or not isinstance(geschaetzt, (int, float)) or not geschaetzt > 0:
            return False
        with self.schloss:
            if not pruefung:
                pause = _zeit(self.daten["pause_bis"])
                if self._abgelaufen(jetzt) or (pause and jetzt < pause):
                    return False
                if self.daten["verbraucht"] + geschaetzt > self.grenze:
                    return False
            if self.daten["gesamt"] + geschaetzt > self.gesamt:
                return False
            self.daten["verbraucht"] += geschaetzt
            self.daten["gesamt"] += geschaetzt
            self.daten["aufrufe"] += 1
            return self._speichere()

    def rechne_ab(self, reserviert: float, wirklich: float | None) -> None:
        """Nach dem Aufruf. Unbekannter Verbrauch (None): die Schätzung bleibt gebucht."""
        if wirklich is None:
            return
        with self.schloss:
            unterschied = max(0.0, wirklich) - reserviert
            for feld in ("verbraucht", "gesamt"):
                self.daten[feld] = max(0.0, self.daten[feld] + unterschied)
            self._speichere()

    def pausiere(self, grund: str, jetzt: datetime | None = None) -> None:
        """Anthropic lehnt ab (kein Guthaben, Schlüssel ungültig): sechs Stunden Ruhe."""
        with self.schloss:
            self.daten["pause_bis"] = ((jetzt or datetime.now()) + PRUEF_ABSTAND).isoformat()
            self.daten["pause_grund"] = grund
            self._speichere()

    def pruefung_faellig(self, jetzt: datetime | None = None) -> bool:
        """Ab dem Tag nach dem Ablauf, höchstens alle sechs Stunden."""
        jetzt = jetzt or datetime.now()
        with self.schloss:
            ablauf = _zeit(self.daten["ablauf"]) or ERSTER_ABLAUF
            zuletzt = _zeit(self.daten["geprueft"])
            return self.zugang and not self.kaputt and jetzt.date() > ablauf.date() and (not zuletzt or jetzt - zuletzt >= PRUEF_ABSTAND)

    def merke_pruefung(self, jetzt: datetime | None = None) -> None:
        with self.schloss:
            self.daten["geprueft"] = (jetzt or datetime.now()).isoformat()
            self._speichere()

    def neuer_zeitraum(self, jetzt: datetime | None = None, schon_verbraucht: float = 0.0) -> None:
        jetzt = jetzt or datetime.now()
        with self.schloss:
            ablauf = _zeit(self.daten["ablauf"]) or ERSTER_ABLAUF
            while ablauf <= jetzt:
                ablauf = _monat_weiter(ablauf)                   # angenommen: wieder ein Monat; sonst lehnt Anthropic ab → Pause
            self.daten.update(ablauf=ablauf.isoformat(), verbraucht=schon_verbraucht, gewarnt=False, pause_bis=None, pause_grund=None)
            self._speichere()

    def warnung_faellig(self) -> str | None:
        """Einmal je Zeitraum bei der Warnschwelle. Gemerkt wird erst nach erfolgreichem Versand (warnung_gesendet)."""
        with self.schloss:
            if self.daten["gewarnt"] or self.daten["verbraucht"] < WARNUNG_EUR:
                return None
            return "api_warnung"

    def warnung_gesendet(self) -> None:
        with self.schloss:
            self.daten["gewarnt"] = True
            self._speichere()

    def stand(self, jetzt: datetime | None = None) -> dict:
        jetzt = jetzt or datetime.now()
        with self.schloss:
            pause = _zeit(self.daten["pause_bis"])
            grund = ("zähler unlesbar" if self.kaputt else "abgelaufen" if self._abgelaufen(jetzt) else
                     self.daten["pause_grund"] if pause and jetzt < pause else
                     "grenze erreicht" if self.daten["verbraucht"] >= self.grenze else None)
            return {"api_an": self.zugang and not grund, "pause": grund, "monat_eur": round(self.daten["verbraucht"], 4),
                    "monat_grenze_eur": self.grenze, "gesamt_eur": round(self.daten["gesamt"], 4), "gesamt_grenze_eur": self.gesamt,
                    "ablauf": self.daten["ablauf"], "aufrufe": self.daten["aufrufe"]}
