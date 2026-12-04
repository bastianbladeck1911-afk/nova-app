#!/usr/bin/python3
"""Butler-Kern: die eine Stelle, mit der iPhone, iPad und Uhr sprechen.

  GET  /kern/stand[?kenne=<marke>]   Zuhause, Aufträge, Kosten. Mit `kenne` wartet die Antwort bis zu 20 s auf eine Änderung.
  POST /kern/eingabe                 {"text", "quelle"} → Absicht erkennen und ausführen oder ans Gerät zurückgeben
  POST /kern/schalten                {"id", "aktion", "wert"} → Sperre prüfen, dann schalten
  POST /kern/antwort                 {"pid", "aid", "frage_id", "text", "quelle"} → Antwort auf genau diese offene Rückfrage
  POST /kern/geraet, /kern/live      Anmeldung für Mitteilungen und Live-Aktivität
  POST /kern/frage                   {"text"} → Antwort als Ereignisstrom
  GET  /kern/wartung                 Funde aus der Wartung (vorerst immer leer)
  GET  /kern/gesund                  nur vom Nova-Server selbst

Der Kern läuft dauerhaft und spricht ohne Prozessstart mit dem Tresor (Zugänge bleiben dort). Aufträge und Fragen
erledigt weiterhin der Nova-Dienst im Hintergrund; der Kern reicht sie durch und rechnet Fortschritt und Restzeit dazu.
Adressen und Zugänge stehen nie im Code: alles kommt aus der Umgebung oder aus dem Tresor.
"""
from __future__ import annotations

import base64, hashlib, http.client, http.server, json, os, re, socket, socketserver, statistics, subprocess, sys, threading, time, urllib.parse
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from absicht import Absicht, erkenne  # noqa: E402
from budget import Budget  # noqa: E402
from sperre import Gesperrt, Sperre  # noqa: E402
import bildschirm  # noqa: E402
import lab  # noqa: E402
import morgen  # noqa: E402
import schnell  # noqa: E402
import stufe2  # noqa: E402
import temperatur  # noqa: E402

PORT = int(os.environ.get("KERN_PORT", "8795"))
NOVA_PORT = int(os.environ.get("NOVA_WEB_PORT", "8790"))                 # der bisherige Nova-Dienst auf demselben Rechner
HA = os.environ.get("KERN_HA", "").rstrip("/")                           # Adresse von Home Assistant, nur aus der Umgebung
TRESOR = os.environ.get("KERN_TRESOR", "/run/nova-tresor/nutzen.sock")
DATEN = Path(os.environ.get("KERN_DATEN", Path.home() / ".local" / "share" / "nova-kern"))
GERAETE = Path(os.environ.get("NOVA_WEB_GERAETE", Path.home() / ".config" / "nova" / "web-geraete"))
SPERRLISTE = Path(os.environ.get("KERN_SPERRLISTE", Path.home() / "Nova-Projekte" / ".haus-sperre.json"))
GRUPPEN = Path(os.environ.get("KERN_GRUPPEN", DATEN / "gruppen.json"))   # eigene Lichtgruppen: Kennung → Mitglieder
PROJEKTE = Path(os.environ.get("NOVA_PROJEKTE", Path.home() / "Nova-Projekte"))
VERLAUF = PROJEKTE / ".frag" / "verlauf.jsonl"            # derselbe Gesprächsverlauf wie beim Nova-Dienst
OHNE_PRUEFUNG = os.environ.get("KERN_TEST") == "1"                       # nur für Tests auf dem Nova-Server selbst


def lies_json(pfad: Path, standard):
    try:
        return json.loads(pfad.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return standard


def protokoll(*teile):
    """Nur Art, Dauer, Ergebnis – nie der Wortlaut einer Eingabe."""
    print(datetime.now().strftime("%H:%M:%S"), *teile, flush=True)


# ---------------------------------------------------------------- Tresor und Home Assistant

def tresor(anfrage: dict, warten: float = 20) -> dict:
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(warten)
    try:
        s.connect(TRESOR)
        s.sendall((json.dumps(anfrage) + "\n").encode())
        puffer = b""
        while not puffer.endswith(b"\n"):
            teil = s.recv(65536)
            if not teil:
                break
            puffer += teil
        return json.loads(puffer)
    finally:
        s.close()


def ha(methode: str, pfad: str, daten=None):
    if not HA:
        raise RuntimeError("Home Assistant ist nicht eingerichtet")
    r = tresor({"op": "http", "name": "homeassistant", "methode": methode, "url": HA + pfad,
                "koepfe": {"Content-Type": "application/json"} if daten is not None else {},
                "daten_b64": base64.b64encode(json.dumps(daten).encode()).decode() if daten is not None else None})
    if r.get("status") not in (200, 201):
        raise RuntimeError(f"Home Assistant antwortet {r.get('status')}")
    return json.loads(r.get("inhalt") or "null")


def nova(methode: str, pfad: str, daten=None, warten: float = 15):
    """Der bisherige Nova-Dienst auf demselben Rechner."""
    v = http.client.HTTPConnection("127.0.0.1", NOVA_PORT, timeout=warten)
    try:
        koerper = json.dumps(daten).encode() if daten is not None else None
        v.request(methode, pfad, body=koerper, headers={"Content-Type": "application/json", "Host": f"127.0.0.1:{NOVA_PORT}", "X-Nova": "1"})
        a = v.getresponse()
        roh = a.read()
        return a.status, (json.loads(roh) if roh else None)
    finally:
        v.close()


# ---------------------------------------------------------------- Zuhause

def zonen(kacheln: list, mitglieder: dict) -> set:
    """Welche Kacheln sind übergreifende Gruppen (eine ganze Zone), deren Lampen schon woanders stehen? Die entfallen.

    Eine Raumgruppe, deren Lampen sonst nirgends auftauchen, bleibt als Kachel stehen (die Sperre prüft dann jedes Mitglied).
    """
    belegt = {k for k in kacheln if k not in mitglieder}
    weg = set()
    for k in sorted((k for k in kacheln if k in mitglieder), key=lambda k: (len(mitglieder[k]), k)):
        teile = set(mitglieder[k])
        for m in mitglieder[k]:
            teile |= set(mitglieder.get(m, []))            # Gruppe in der Gruppe: deren Lampen zählen mit
        if teile & belegt or any(m in mitglieder for m in mitglieder[k]):
            weg.add(k)
        else:
            belegt |= teile | {k}
    return weg


class Zuhause:
    """Lageplan vom Nova-Dienst, Namen und Szenen-Mitglieder aus Home Assistant, dazu die Sperre."""

    def __init__(self):
        self.schloss = threading.Lock()
        self.plan = {"raeume": [], "szenen": []}
        self.namen: dict[str, str] = {}
        self.mitglieder: dict[str, list[str]] = {}
        self.dimmbar: set[str] = set()
        self.erwartet: dict[str, tuple[float, dict]] = {}
        self.sperre = Sperre({})
        self.zuletzt_plan = 0.0
        self.zuletzt_namen = 0.0
        self.messwerte: list[float] = []

    def lade_namen(self):
        """Namen aller Geräte und Mitglieder der Szenen und Gruppen – direkt aus Home Assistant."""
        namen, mitglieder, dimmbar, hue_gruppen, szenen_gruppe = {}, {}, set(), {}, {}
        for z in ha("GET", "/api/states"):
            kennung, attr = z.get("entity_id", ""), z.get("attributes") or {}
            if isinstance(attr.get("friendly_name"), str):
                namen[kennung] = attr["friendly_name"]
            modi = attr.get("supported_color_modes")
            if kennung.startswith("light.") and isinstance(modi, list) and modi and modi != ["onoff"] and not attr.get("is_hue_group"):
                dimmbar.add(kennung)
            m = attr.get("entity_id")
            if isinstance(m, list) and all(isinstance(x, str) for x in m):
                mitglieder[kennung] = m
                if attr.get("is_hue_group") and isinstance(attr.get("friendly_name"), str):
                    hue_gruppen[attr["friendly_name"]] = m
            if kennung.startswith("scene.") and isinstance(attr.get("group_name"), str):
                szenen_gruppe[kennung] = attr["group_name"]
        for kennung, gruppe in szenen_gruppe.items():          # eine Hue-Szene schaltet die Lampen ihres Raums oder ihrer Zone
            if gruppe in hue_gruppen:
                mitglieder[kennung] = hue_gruppen[gruppe]
        for kennung, g in (lies_json(GRUPPEN, {}) or {}).items():
            if isinstance(g, dict) and isinstance(g.get("mitglieder"), list):
                mitglieder[kennung] = [str(x) for x in g["mitglieder"]]
        with self.schloss:
            self.namen, self.mitglieder, self.dimmbar, self.zuletzt_namen = namen, mitglieder, dimmbar, time.time()

    def lade_plan(self):
        status, plan = nova("GET", "/api/haus")
        if status != 200 or not isinstance(plan, dict):
            raise RuntimeError("Lageplan nicht lesbar")
        with self.schloss:
            mitglieder, namen, dimmbar = dict(self.mitglieder), dict(self.namen), set(self.dimmbar)
        kacheln = {g["id"]: g.get("name") for raum in plan.get("raeume") or [] for g in raum.get("geraete") or []
                   if isinstance(g.get("id"), str) and not g.get("gesperrt")}
        erlaubt = {k: {"name": n} for k, n in kacheln.items() if k not in zonen(list(kacheln), mitglieder)}
        for s in plan.get("szenen") or []:
            if isinstance(s.get("id"), str):
                erlaubt[s["id"]] = {"name": s.get("name")}
        for kennung, eintrag in erlaubt.items():
            # Alles, wozu Mitglieder bekannt sind, ist eine Gruppe – auch wenn es sich als einzelne Lampe ausgibt.
            # Fehlt der Name eines Mitglieds, bleibt er leer, und die Sperre lehnt die ganze Gruppe ab.
            if kennung in mitglieder:
                eintrag["mitglieder"] = [{"kennung": m, "name": namen.get(m), "dimmbar": m in dimmbar} for m in mitglieder[kennung]]
            elif kennung.split(".", 1)[0] in ("gruppe", "scene"):
                eintrag["mitglieder"] = []
        with self.schloss:
            self.plan, self.zuletzt_plan = plan, time.time()
            self.sperre = Sperre(erlaubt, set(lies_json(SPERRLISTE, []) or []))

    def frisch(self, hoechstens: float = 1.5):
        if time.time() - self.zuletzt_namen > 300:
            self.lade_namen()
        if time.time() - self.zuletzt_plan > hoechstens:
            self.lade_plan()

    def sicht(self) -> dict:
        """Was die App zeigt: Räume mit schaltbaren Geräten, Szenen – ohne alles Gesperrte."""
        with self.schloss:
            plan, erwartet, sperre = self.plan, dict(self.erwartet), self.sperre
        jetzt = time.time()
        raeume = []
        for raum in plan.get("raeume") or []:
            geraete = []
            for g in raum.get("geraete") or []:
                kennung = g.get("id")
                art = str(kennung).split(".", 1)[0]
                schaltbar = sperre.darf(kennung, "an") or sperre.darf(kennung, "aus")
                if art in ("light", "gruppe", "switch", "fan", "vacuum", "media_player", "cover") and not schaltbar:
                    continue                                    # Gesperrtes taucht in der App gar nicht erst auf
                eintrag = {"id": kennung, "art": art, "name": g.get("name"), "an": bool(g.get("an")), "erreichbar": g.get("erreichbar", True),
                           "helligkeit": g.get("helligkeit") or 0, "zustand": g.get("zustand"), "klasse": g.get("klasse"), "wert": g.get("wert"),
                           "licht": g.get("licht"), "schaltbar": schaltbar}
                soll = erwartet.get(kennung)
                if soll and jetzt - soll[0] < 4:                # eben geschaltet: Sollstand zeigen, bis Home Assistant nachzieht
                    eintrag.update(soll[1])
                geraete.append(eintrag)
            raeume.append({"name": raum.get("name"), "temperatur": temperatur.lies(raum.get("temperatur")), "geraete": geraete})
        szenen = [{"id": s["id"], "name": s.get("name"), "raum": s.get("raum")} for s in plan.get("szenen") or []
                  if sperre.darf(s.get("id"), "an")]
        return {"raeume": raeume, "szenen": szenen, "letzte_szene": (plan.get("letzte_szene") or {}).get("id")}

    def namen_fuer_absicht(self) -> list[str]:
        sicht = self.sicht()
        return sorted({r["name"] for r in sicht["raeume"] if r["name"] and any(g["art"] in ("light", "gruppe") for g in r["geraete"])} |
                      {g["name"] for r in sicht["raeume"] for g in r["geraete"] if g["art"] in ("light", "gruppe") and g["name"]})

    def schalte(self, kennung, aktion, wert=None) -> dict:
        """Sperre prüfen, dann schalten. Einzelne Lampen und Schalter gehen direkt, Gruppen und Szenen über den Nova-Dienst."""
        self.frisch(30)
        with self.schloss:
            sperre = self.sperre
        art = sperre.pruefe(kennung, aktion)                    # wirft Gesperrt
        beginn = time.perf_counter()
        soll = {}
        if art in ("light", "switch", "fan", "vacuum") and aktion in ("an", "aus", "helligkeit"):
            daten = {"entity_id": kennung}
            if aktion == "helligkeit":
                if art != "light":
                    raise Gesperrt("Aktion für diese Geräteart nicht erlaubt")
                daten["brightness_pct"] = max(1, min(100, int(wert if wert is not None else 100)))
                soll = {"an": True, "helligkeit": daten["brightness_pct"]}
            else:
                soll = {"an": aktion == "an"}
            dienst = {"vacuum": {"an": "start", "aus": "return_to_base"}}.get(art, {"an": "turn_on", "aus": "turn_off"})
            ha("POST", f"/api/services/{art}/{dienst['aus' if aktion == 'aus' else 'an']}", daten)
            weg = "direkt"
        else:
            status, antwort = nova("POST", "/api/haus/schalten", {"id": kennung, "aktion": aktion, "wert": wert})
            if status == 403:
                raise Gesperrt((antwort or {}).get("fehler", "gesperrt"))
            if status != 200:
                raise RuntimeError((antwort or {}).get("fehler", "Schalten fehlgeschlagen"))
            if aktion in ("an", "aus"):
                soll = {"an": aktion == "an"}
            elif aktion == "helligkeit":
                soll = {"an": True, "helligkeit": max(1, min(100, int(wert or 100)))}
            weg = "nova"
        ms = (time.perf_counter() - beginn) * 1000
        with self.schloss:
            if soll:
                self.erwartet[kennung] = (time.time(), soll)
            self.messwerte = (self.messwerte + [ms])[-200:]
            self.zuletzt_plan = 0                                # nächste Abfrage holt frisch
        protokoll("schalten", art, aktion, weg, f"{ms:.0f} ms")
        return {"ok": True, "ms": round(ms), "weg": weg}

    def fuer_ziel(self, ziel: str, aktion: str, wert=None) -> int:
        """„alle“, ein Raum oder ein Name → jede Lampe einzeln durch die Sperre. Gibt die Anzahl geschalteter Lampen zurück."""
        z = ziel.lower()
        treffer = []
        for raum in self.sicht()["raeume"]:
            for g in raum["geraete"]:
                if g["art"] not in ("light", "gruppe") or not g["schaltbar"]:
                    continue
                if z == "alle" or z == str(raum["name"]).lower() or z == str(g["name"]).lower():
                    if aktion != "aus" or g["an"] or z != "alle":
                        treffer.append(g["id"])
        n = 0
        for kennung in treffer:
            try:
                self.schalte(kennung, {"hell": "helligkeit"}.get(aktion, aktion), wert)
                n += 1
            except (Gesperrt, RuntimeError, OSError) as f:
                protokoll("schalten übersprungen", type(f).__name__)
        return n


# ---------------------------------------------------------------- Aufträge: Fortschritt und Restzeit

class Fortschritt:
    """Der Nova-Dienst meldet Schritte in Worten. Daraus werden Prozent und eine geschätzte Restzeit."""

    def __init__(self, datei: Path):
        self.datei = datei
        self.schritte: dict[str, list[str]] = {}
        self.dauern: list[float] = lies_json(datei, {}).get("dauern", [])[-40:]
        self.gezaehlt: set[str] = set()

    @staticmethod
    def _sekunden(text) -> float | None:
        try:
            return datetime.fromisoformat(str(text)).timestamp()
        except ValueError:
            return None

    def ergaenze(self, a: dict) -> dict:
        aid, status = a.get("id", ""), a.get("status")
        liste = self.schritte.setdefault(aid, [])
        if a.get("stand") and (not liste or liste[-1] != a["stand"]):
            liste.append(a["stand"])
        beginn, ende = self._sekunden(a.get("beginn")), self._sekunden(a.get("ende"))
        if status in ("erledigt", "fehler"):
            if status == "erledigt" and beginn and ende and aid not in self.gezaehlt:
                self.gezaehlt.add(aid)
                self.dauern = (self.dauern + [ende - beginn])[-40:]
                try:
                    self.datei.write_text(json.dumps({"dauern": self.dauern}), encoding="utf-8")
                except OSError:
                    pass
            prozent, rest = 100, 0
        else:
            ueblich = statistics.median(self.dauern) if len(self.dauern) >= 3 else 90.0
            lauf = max(0.0, time.time() - beginn) if beginn else 0.0
            # je Schritt ein Stück näher ans Ziel, dazu die verstrichene Zeit; nie 100 %, solange nicht fertig
            nach_schritten = 1 - 0.8 ** max(1, len(liste))
            nach_zeit = lauf / (lauf + ueblich)
            prozent = int(round(100 * min(0.95, max(nach_schritten, nach_zeit) * 0.6 + min(nach_schritten, nach_zeit) * 0.4)))
            rest = None if status == "wartet" else max(10, int(ueblich - lauf)) if lauf < ueblich else 30
        return {"id": aid, "pid": a.get("pid"), "projekt": a.get("name"), "titel": a.get("auftrag"), "status": status,
                "stand": a.get("stand") or "", "ergebnis": (status in ("erledigt", "wartet") and a.get("antwort")) or a.get("ergebnis") or "", "frage": a.get("frage"),
                "frage_id": fragen_id(aid, a["frage"]["text"]) if status == "wartet" and isinstance(a.get("frage"), dict)
                and isinstance(a["frage"].get("text"), str) else None,
                "prozent": prozent, "rest_sekunden": rest, "rest_geschaetzt": True, "beginn": a.get("beginn")}


# ---------------------------------------------------------------- Antworten gehören zu genau einer offenen Frage

def fragen_id(aid: str, fragetext: str) -> str:
    """Eindeutige Kennung einer Rückfrage. Die App bildet sie genauso (auch aus dem Text einer Mitteilung, der auf 300 Zeichen gekürzt ist)."""
    return hashlib.sha256((aid + "|" + fragetext[:300]).encode("utf-8")).hexdigest()[:16]


class AntwortAbgelehnt(Exception):
    pass


def pruefe_antwort(a: dict, auftraege: list, beantwortet: set) -> dict:
    """Prüft eine Antwort gegen die offenen Aufträge. Fehlt etwas oder ist die Frage nicht mehr offen: ablehnen – nie raten."""
    pid, aid, fid, text = a.get("pid"), a.get("aid"), a.get("frage_id"), a.get("text")
    if not isinstance(pid, str) or not re.fullmatch(r"[a-z0-9-]{1,40}", pid):
        raise AntwortAbgelehnt("Projekt fehlt")
    if not isinstance(aid, str) or not re.fullmatch(r"[0-9a-f]{10}", aid):
        raise AntwortAbgelehnt("Auftrag fehlt")
    if not isinstance(fid, str) or not re.fullmatch(r"[0-9a-f]{16}", fid):
        raise AntwortAbgelehnt("Frage fehlt")
    if not isinstance(text, str) or not text.strip():
        raise AntwortAbgelehnt("Antwort leer")
    if fid in beantwortet:
        raise AntwortAbgelehnt("Diese Frage ist schon beantwortet")
    auftrag = next((x for x in auftraege if isinstance(x, dict) and x.get("id") == aid), None)
    frage = (auftrag or {}).get("frage")
    if not auftrag or auftrag.get("status") != "wartet" or not isinstance(frage, dict) or not isinstance(frage.get("text"), str):
        raise AntwortAbgelehnt("Diese Frage ist nicht mehr offen")
    if auftrag.get("pid") != pid or fragen_id(aid, frage["text"]) != fid:
        raise AntwortAbgelehnt("Die Antwort passt nicht zu dieser Frage")
    # Der Nova-Dienst nimmt Antworten bisher nur je Projekt an. Warten dort mehrere Fragen, wäre die Zuordnung nicht sicher: ablehnen.
    wartend = [x for x in auftraege if isinstance(x, dict) and x.get("pid") == pid and x.get("status") == "wartet"]
    if len(wartend) != 1:
        raise AntwortAbgelehnt("In diesem Projekt warten mehrere Fragen – bitte im Chat beantworten")
    return {"pid": pid, "text": " ".join(text.split())[:2000]}


BEANTWORTET: set = set()
ANTWORT_SCHLOSS = threading.Lock()


# ---------------------------------------------------------------- Zugang (wie beim Nova-Dienst: nur freigegebene Tailnet-Geräte)

_whois: dict[str, tuple[float, str | None]] = {}
_namen: set[str] | None = None


def eigene_namen() -> set[str]:
    namen = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
    try:
        d = json.loads(subprocess.run(["tailscale", "status", "--json"], capture_output=True, text=True, timeout=5).stdout)
        dns = (d.get("Self") or {}).get("DNSName", "").rstrip(".").lower()
        if dns:
            namen |= {dns, dns + ":443"}
    except Exception:
        pass
    return namen


def geraet_von(ip: str) -> str | None:
    zeit, kennung = _whois.get(ip, (0, None))
    if time.time() - zeit < (300 if kennung else 5):
        return kennung
    try:
        r = subprocess.run(["tailscale", "whois", "--json", ip], capture_output=True, text=True, timeout=5)
        kennung = ((json.loads(r.stdout) if r.returncode == 0 else {}).get("Node") or {}).get("StableID")
    except Exception:
        kennung = _whois.get(ip, (0, None))[1]
    _whois[ip] = (time.time(), kennung)
    return kennung


def erlaubte_geraete() -> set[str]:
    try:
        return {z.split("#")[0].strip() for z in GERAETE.read_text(encoding="utf-8").splitlines() if z.split("#")[0].strip()}
    except OSError:
        return set()


def zugelassen(anfrage) -> tuple[bool, bool]:
    """(erlaubt, kommt vom Nova-Server selbst)"""
    global _namen
    if _namen is None:
        _namen = eigene_namen()
    host = (anfrage.headers.get("Host") or "").lower()
    if anfrage.client_address[0] != "127.0.0.1" or host not in _namen:
        return False, False
    weiter = anfrage.headers.get("X-Forwarded-For")
    if not weiter:
        return host.startswith(("127.0.0.1:", "localhost:")), True
    kennung = geraet_von(weiter.split(",")[-1].strip())
    return bool(kennung) and kennung in erlaubte_geraete(), False


# ---------------------------------------------------------------- HTTP

ZUHAUSE = Zuhause()
FORTSCHRITT: Fortschritt | None = None
BUDGET: Budget | None = None
LAB = None
_aktiv = {"zeit": 0.0}


def lies_auftraege(hole=None) -> tuple[list, str | None]:
    """Aufträge vom Nova-Dienst. Ein Fehler wird ausdrücklich gemeldet – eine leere Liste heißt nur dann „nichts offen“, wenn kein Fehler dabei steht."""
    try:
        status, d = (hole or (lambda: nova("GET", "/api/auftraege", warten=5)))()
        if status != 200 or not isinstance(d, dict) or not isinstance(d.get("auftraege"), list):
            return [], "Aufträge sind gerade nicht lesbar."
        return [FORTSCHRITT.ergaenze(a) if FORTSCHRITT else a for a in d["auftraege"]], None
    except Exception as f:
        protokoll("stand: Aufträge", type(f).__name__)
        return [], "Aufträge sind gerade nicht lesbar."


def stand() -> dict:
    _aktiv["zeit"] = time.time()
    try:
        ZUHAUSE.frisch()
        haus, haus_fehler = ZUHAUSE.sicht(), None
    except Exception as f:
        haus, haus_fehler = ZUHAUSE.sicht(), "Home Assistant ist gerade nicht erreichbar."
        protokoll("stand: Zuhause", type(f).__name__)
    auftraege, auftraege_fehler = lies_auftraege()
    inhalt = {"haus": haus, "haus_fehler": haus_fehler, "auftraege": auftraege, "auftraege_fehler": auftraege_fehler,
              "kosten": BUDGET.stand() if BUDGET else None}
    # Prozent und Restzeit ändern sich laufend; die Marke soll nur bei echten Änderungen wechseln
    fest = {"haus": haus, "f": haus_fehler, "af": auftraege_fehler, "a": [(a["id"], a["status"], a["stand"], a["prozent"] // 5) for a in auftraege]}
    inhalt["marke"] = hashlib.sha256(json.dumps(fest, sort_keys=True, ensure_ascii=False).encode()).hexdigest()[:16]
    return inhalt


def zugang_da() -> bool:
    try:
        return any(z.get("name") == stufe2.ZUGANG for z in tresor({"op": "liste"}, 5).get("zugaenge", []))
    except (OSError, ValueError, AttributeError):
        return False


def melde_warnung():
    art = BUDGET.warnung_faellig() if BUDGET else None
    if art:
        try:
            if nova("POST", "/api/hinweis", {"art": art}, warten=5)[0] == 202:
                BUDGET.warnung_gesendet()
        except Exception as f:
            protokoll("warnung nicht gesendet", type(f).__name__)


def api_waechter():
    """Merkt, wenn der Zugang dazukommt oder verschwindet, und prüft nach Ablauf auf neues Guthaben."""
    while True:
        time.sleep(60)
        try:
            BUDGET.zugang = zugang_da()
            if BUDGET.pruefung_faellig() and BUDGET.stand()["pause"] == "abgelaufen":
                stufe2.pruefe_guthaben(tresor, BUDGET, protokoll=protokoll)
        except Exception as f:
            protokoll("api-wächter", type(f).__name__)


_wetter = {"zeit": 0.0, "wert": None}


def schnelle_antwort(text: str) -> str | None:
    """Direkt über die API; None heißt: der Nova-Dienst antwortet wie bisher."""
    if not BUDGET or not BUDGET.stand()["api_an"]:
        return None
    try:
        if time.time() - _wetter["zeit"] > 600:
            status, d = nova("GET", "/api/start", warten=6)
            _wetter.update(zeit=time.time(), wert=(d or {}).get("wetter") if status == 200 else None)
    except Exception:
        _wetter.update(zeit=time.time(), wert=None)
    try:
        raeume = ZUHAUSE.sicht()["raeume"] if schnell.HAUSFRAGE.search(text) else []
        p = lies_json(PROJEKTE / ".profil.json", {}) or {}
        daten = schnell.daten_block(str(p.get("ort") or ""), _wetter["wert"], raeume, datetime.now())
        antwort = schnell.antworte(tresor, BUDGET, text, daten, schnell.lies_verlauf(VERLAUF), protokoll)
    except Exception as f:
        protokoll("schnell: fehler", type(f).__name__)
        return None
    if antwort:
        schnell.merke(VERLAUF, text, antwort)
    melde_warnung()
    return antwort


def morgen_antwort() -> str:
    try:
        status, start = nova("GET", "/api/start", warten=8)
    except Exception:
        status, start = 0, None
    try:
        ZUHAUSE.frisch(30)
    except Exception:
        pass
    return morgen.ueberblick(start if status == 200 else None, ZUHAUSE.sicht()["raeume"], lies_auftraege()[0], datetime.now())


def eingabe(text: str, quelle: str) -> dict:
    beginn = time.perf_counter()
    ansicht = bildschirm.ruf(text)
    if ansicht:
        return bildschirm.zeige(nova, ansicht, protokoll)
    if morgen.ist_ruf(text):                                    # vor der Erkennung: „morgen“ ist hier kein Tag
        protokoll("eingabe", quelle, "morgenüberblick")
        return {"art": "frage", "sicher": 1.0, "kurz": "Guten Morgen", "grund": "Überblick"}
    try:
        ZUHAUSE.frisch(30)
        namen = ZUHAUSE.namen_fuer_absicht()
    except Exception:
        namen = []
    jetzt = datetime.now()
    a = erkenne(text, jetzt, namen)
    if a.art == "unklar" and schnell.ist_nachfrage(text, VERLAUF):
        a = Absicht("frage", 0.8, titel=text, grund="Rückfrage zum Gespräch")
    if BUDGET and stufe2.noetig(a):                             # nur wenn die Regeln nicht sicher sind: Claude Haiku
        a = stufe2.deute(tresor, BUDGET, text, jetzt, namen, a, protokoll) or a
        melde_warnung()
    antwort = {"art": a.art, "sicher": a.sicher, "kurz": "", "grund": a.grund}
    if a.art == "licht":
        n = ZUHAUSE.fuer_ziel(a.licht["ziel"], a.licht["aktion"], a.licht.get("wert"))
        antwort["kurz"] = a.kurz() if n else "Dazu habe ich kein Licht gefunden"
        antwort["geschaltet"] = n
    elif a.art in ("termin", "erinnerung"):
        # Das Gerät trägt selbst in Apple Kalender oder Erinnerungen ein. Unsicher → die App fragt mit einem Tipp nach.
        antwort.update(kurz=a.kurz(), titel=a.titel, wann=a.wann.isoformat() if a.wann else None, bis=a.bis.isoformat() if a.bis else None,
                       unsicher=a.sicher < 0.6)
    elif a.art == "frage":
        antwort["kurz"] = "Ich schaue nach"                     # die App holt die Antwort über /kern/frage
    else:
        status, _ = nova("POST", "/api/eingang", {"text": text, "quelle": quelle})
        antwort.update(art="auftrag", kurz="läuft" if status in (200, 202) else "Das hat gerade nicht geklappt")
    protokoll("eingabe", quelle, antwort["art"], f"{(time.perf_counter() - beginn) * 1000:.0f} ms")
    return antwort


def kopf_unklar(kopf) -> bool:
    """Mehrfache Länge oder verdorbene Kopfzeilen: Hinter einer solchen Zeile gehen Angaben wie X-Forwarded-For verloren."""
    verdorben = ("MissingHeaderBodySeparatorDefect", "FirstHeaderLineIsContinuationDefect", "MisplacedEnvelopeHeaderDefect", "InvalidHeaderDefect")
    return (len(kopf.get_all("Content-Length") or []) > 1 or any(type(f).__name__ in verdorben for f in kopf.defects)
            or any("\n" in str(w) or "\r" in str(w) for w in kopf.values()))


class Behandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _sende(self, status: int, daten):
        roh = json.dumps(daten, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(roh)))
        self.send_header("Cache-Control", "no-store")
        if status >= 400 or self.close_connection:
            # Nach einer Ablehnung liegt vielleicht noch ein ungelesener Körper in der Leitung. Bliebe die Verbindung offen,
            # würde er als nächste Anfrage gelesen – an allen Prüfungen vorbei. Darum: Verbindung schließen.
            self.close_connection = True
            self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(roh)

    def _sauber(self) -> bool:
        """Anfragen mit Transfer-Encoding nimmt der Kern nie an; ein GET mit Körper beendet die Verbindung."""
        laengen = self.headers.get_all("Content-Length") or []
        if kopf_unklar(self.headers) or self.headers.get("Transfer-Encoding") is not None or any(not (w.strip().isascii() and w.strip().isdigit()) for w in laengen):
            self._sende(400, {"fehler": "Diese Übertragungsart nehme ich nicht an."})
            return False
        if self.command != "GET" or laengen:               # nach einem Körper nie weiterlesen
            self.close_connection = True
        return True

    def _koerper(self, grenze: int = 64_000) -> dict:
        laenge = int(self.headers.get("Content-Length") or 0)
        if laenge <= 0 or laenge > grenze:
            raise ValueError("Inhalt fehlt oder ist zu groß")
        d = json.loads(self.rfile.read(laenge))
        if not isinstance(d, dict):
            raise ValueError("Inhalt ungültig")
        return d

    def _pruefe(self) -> tuple[bool, bool]:
        if OHNE_PRUEFUNG and self.client_address[0] == "127.0.0.1":
            return True, True
        return zugelassen(self)

    def do_GET(self):
        if not self._sauber():
            return
        erlaubt, lokal = self._pruefe()
        if not erlaubt:
            return self._sende(403, {"fehler": "Dieses Gerät ist nicht freigegeben."})
        teile = urllib.parse.urlsplit(self.path)
        if teile.path == "/kern/gesund":
            if not lokal:
                return self._sende(403, {"fehler": "nur vom Nova-Server"})
            w = ZUHAUSE.messwerte
            return self._sende(200, {"ok": True, "schaltungen": len(w), "median_ms": round(statistics.median(w)) if w else None,
                                     "max_ms": round(max(w)) if w else None})
        if teile.path == "/kern/stand":
            kenne = urllib.parse.parse_qs(teile.query).get("kenne", [""])[0]
            ende = time.time() + (20 if kenne else 0)
            while True:
                s = stand()
                if s["marke"] != kenne or time.time() >= ende:
                    return self._sende(200, s)
                time.sleep(0.7)
        if teile.path == "/kern/lab":
            if not LAB:
                return self._sende(503, {"fehler": "Das Trading Lab ist gerade nicht verfügbar."})
            return self._sende(200, LAB.sicht())
        if teile.path == "/kern/wartung":
            # Wartung: vorerst leer. Es laufen keine Prüfungen; welche es geben soll, wird später entschieden.
            # Ein Fund hat: id, titel, kurz, dringlichkeit (hinweis | bald | dringend), zeit und optional beheben (Kennung einer festen Abhilfe).
            return self._sende(200, {"funde": []})
        self._sende(404, {"fehler": "Nicht gefunden"})

    def do_POST(self):
        if not self._sauber():
            return
        erlaubt, _ = self._pruefe()
        if not erlaubt:
            return self._sende(403, {"fehler": "Dieses Gerät ist nicht freigegeben."})
        weg = urllib.parse.urlsplit(self.path).path
        # Schreibzugriffe nur von der App selbst: eine fremde Webseite im Browser kann diesen Kopf nicht setzen
        herkunft = self.headers.get("Origin")
        if self.headers.get("X-Nova") != "1" or (herkunft and urllib.parse.urlsplit(herkunft).netloc != self.headers.get("Host")):
            return self._sende(403, {"fehler": "Fremde Herkunft"})
        try:
            a = self._koerper()
            if weg == "/kern/schalten":
                try:
                    return self._sende(200, ZUHAUSE.schalte(a.get("id"), a.get("aktion"), a.get("wert")))
                except Gesperrt as f:
                    protokoll("schalten gesperrt")
                    return self._sende(403, {"fehler": "Das schalte ich nicht: " + str(f)})
            if weg == "/kern/eingabe":
                text = " ".join(str(a.get("text", "")).split())[:2000]
                if not text:
                    return self._sende(400, {"fehler": "Eingabe leer"})
                return self._sende(200, eingabe(text, str(a.get("quelle", "app"))[:10]))
            if weg == "/kern/antwort":
                with ANTWORT_SCHLOSS:                           # zwei gleichzeitige Antworten auf dieselbe Frage: nur die erste gilt
                    status, d = nova("GET", "/api/auftraege", warten=5)
                    if status != 200:
                        return self._sende(502, {"fehler": "Das hat gerade nicht geklappt."})
                    try:
                        gut = pruefe_antwort(a, (d or {}).get("auftraege") or [], BEANTWORTET)
                    except AntwortAbgelehnt as f:
                        protokoll("antwort abgelehnt")
                        return self._sende(409, {"fehler": str(f)})
                    quelle = str(a.get("quelle", "mitteilung"))[:12]
                    status, d = nova("POST", f"/api/projekte/{gut['pid']}/antwort",
                                     {"text": gut["text"], "quelle": quelle, "aid": a["aid"], "frage_id": a["frage_id"]})
                    if status in (200, 202):
                        BEANTWORTET.add(a["frage_id"])
                protokoll("antwort", quelle, status)
                return self._sende(200 if status in (200, 202) else status, d or {"ok": status in (200, 202)})
            if weg in ("/kern/geraet", "/kern/live"):
                status, d = nova("POST", "/api" + weg[5:], a)
                return self._sende(status, d or {})
            if weg == "/kern/lab":
                bot = a.get("bot")
                if not LAB or not LAB.befehl(str(a.get("aktion", "")), str(bot) if bot else None):
                    return self._sende(400, {"fehler": "Das geht im Trading Lab nicht."})
                protokoll("lab: befehl", str(a.get("aktion"))[:6])
                return self._sende(200, LAB.sicht())
            if weg == "/kern/frage":
                return self._frage(str(a.get("text", "")).strip()[:2000])
        except (ValueError, json.JSONDecodeError) as f:
            return self._sende(400, {"fehler": str(f)[:120]})
        except Exception as f:
            protokoll("fehler", weg, type(f).__name__)
            return self._sende(502, {"fehler": "Das hat gerade nicht geklappt."})
        self._sende(404, {"fehler": "Nicht gefunden"})

    def _frage(self, text: str):
        """Antwort des Nova-Dienstes als Ereignisstrom durchreichen."""
        if not text:
            return self._sende(400, {"fehler": "Frage leer"})
        try:
            if morgen.ist_ruf(text):
                selbst = morgen_antwort()
                protokoll("frage: Morgenüberblick")
            else:
                ZUHAUSE.frisch(30)
                selbst = temperatur.antwort(text, ZUHAUSE.sicht()["raeume"])
        except Exception:
            selbst = None                                       # Zuhause nicht lesbar: Nova antwortet wie bisher
        if selbst:
            if not morgen.ist_ruf(text):
                protokoll("frage: Temperatur selbst beantwortet")
        else:
            selbst = schnelle_antwort(text)
        if selbst:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            self.wfile.write(f"data: {json.dumps({'teil': selbst}, ensure_ascii=False)}\n\n".encode())
            return
        v = http.client.HTTPConnection("127.0.0.1", NOVA_PORT, timeout=180)
        try:
            v.request("POST", "/api/frag", body=json.dumps({"text": text}).encode(),
                      headers={"Content-Type": "application/json", "Host": f"127.0.0.1:{NOVA_PORT}", "X-Nova": "1"})
            antwort = v.getresponse()
            if antwort.status != 200:
                roh = antwort.read()
                return self._sende(antwort.status, json.loads(roh) if roh else {"fehler": "Nova antwortet gerade nicht"})
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            while True:
                zeile = antwort.readline()
                if not zeile:
                    break
                self.wfile.write(zeile)
                self.wfile.flush()
        except OSError:
            pass
        finally:
            v.close()


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def waechter():
    """Hält den Stand warm, solange ein Gerät hinschaut."""
    while True:
        time.sleep(1.5)
        if time.time() - _aktiv["zeit"] < 30:
            try:
                ZUHAUSE.frisch(1.2)
            except Exception:
                pass


def lab_meldung(art: str):
    try:
        nova("POST", "/api/hinweis", {"art": art}, warten=5)
    except Exception as f:
        protokoll("lab: Meldung nicht gesendet", type(f).__name__)


def main():
    global FORTSCHRITT, BUDGET, LAB
    DATEN.mkdir(parents=True, exist_ok=True)
    os.chmod(DATEN, 0o700)
    FORTSCHRITT = Fortschritt(DATEN / "fortschritt.json")
    BUDGET = Budget(DATEN / "kosten.json", zugang_vorhanden=zugang_da())
    protokoll("Claude-API:", "an" if BUDGET.stand()["api_an"] else "aus")
    try:
        ZUHAUSE.lade_namen()
        ZUHAUSE.lade_plan()
        protokoll("Zuhause geladen:", sum(len(r["geraete"]) for r in ZUHAUSE.sicht()["raeume"]), "Geräte sichtbar")
    except Exception as f:
        protokoll("Zuhause noch nicht lesbar:", type(f).__name__)
    threading.Thread(target=waechter, daemon=True).start()
    threading.Thread(target=api_waechter, daemon=True).start()
    try:
        LAB = lab.Lab(PROJEKTE / ".lab", tresor, BUDGET, protokoll, lab_meldung)
        threading.Thread(target=LAB.laufe, daemon=True).start()
        protokoll("Trading Lab:", "läuft" if LAB.d["an"] else "pausiert", len(LAB.aktive()), "Bots")
    except Exception as f:
        protokoll("Trading Lab nicht gestartet:", type(f).__name__)
    protokoll("Butler-Kern läuft an 127.0.0.1, Port", PORT)
    Server(("127.0.0.1", PORT), Behandler).serve_forever()


if __name__ == "__main__":
    main()
