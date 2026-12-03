"""Kostenwächter für die Claude-API: harte Grenzen, bevor ein Aufruf hinausgeht.

Basti 03.12.2026: Das Abo bringt 100 $ API-Guthaben je Monat; Nova darf davon 80 je Monat nutzen, 20 bleiben Reserve.
Gebucht wird in Dollar (die Feldnamen `_eur` stammen von früher). Die Gesamtgrenze ist nur noch ein Fangnetz für ein Jahr.
Der Kern ruft die API nur über `darf()` → Aufruf → `buche()`. Ohne hinterlegten Zugang ist die API ganz aus.
"""
from __future__ import annotations

import json, threading
from datetime import datetime
from pathlib import Path

GESAMT_EUR = 960.0
MONAT_EUR = 80.0


class Budget:
    def __init__(self, datei: Path, gesamt: float = GESAMT_EUR, monat: float = MONAT_EUR, zugang_vorhanden: bool = False):
        self.datei, self.gesamt, self.monat, self.zugang = datei, gesamt, monat, zugang_vorhanden
        self.schloss = threading.Lock()
        try:
            self.daten = json.loads(datei.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            self.daten = {"gesamt": 0.0, "monate": {}, "aufrufe": 0}

    @staticmethod
    def _monat(jetzt: datetime | None = None) -> str:
        return (jetzt or datetime.now()).strftime("%Y-%m")

    def darf(self, geschaetzt_eur: float, jetzt: datetime | None = None) -> bool:
        """Vor jedem Aufruf fragen. Unbekannte oder unsinnige Schätzung heißt nein."""
        if not self.zugang or not isinstance(geschaetzt_eur, (int, float)) or geschaetzt_eur <= 0:
            return False
        with self.schloss:
            im_monat = self.daten["monate"].get(self._monat(jetzt), 0.0)
            return im_monat + geschaetzt_eur <= self.monat and self.daten["gesamt"] + geschaetzt_eur <= self.gesamt

    def buche(self, eur: float, jetzt: datetime | None = None) -> None:
        with self.schloss:
            m = self._monat(jetzt)
            self.daten["monate"][m] = round(self.daten["monate"].get(m, 0.0) + max(0.0, eur), 6)
            self.daten["gesamt"] = round(self.daten["gesamt"] + max(0.0, eur), 6)
            self.daten["aufrufe"] += 1
            try:
                self.datei.write_text(json.dumps(self.daten), encoding="utf-8")
            except OSError:
                pass

    def stand(self, jetzt: datetime | None = None) -> dict:
        with self.schloss:
            return {"api_an": self.zugang, "monat_eur": round(self.daten["monate"].get(self._monat(jetzt), 0.0), 4), "monat_grenze_eur": self.monat,
                    "gesamt_eur": round(self.daten["gesamt"], 4), "gesamt_grenze_eur": self.gesamt, "aufrufe": self.daten["aufrufe"]}
