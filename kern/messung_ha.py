"""Messung ①: Wie lange braucht ein Lichtbefehl über Home Assistant, bis HA „erledigt“ meldet?

Schaltet nichts sichtbar: Es wird nur „an“ an Lampen gesendet, die bereits an sind (Helligkeit und Farbe bleiben).
Angesprochen werden ausschließlich Kennungen aus der festen Liste RELIEF_MESS_LAMPEN (durch Komma getrennt), und davon
nur dimmbare Einzellampen. Ohne diese Liste oder wenn keine davon an ist, wird nur gelesen.
Der Zugang kommt aus dem Tresor; die Adresse steht in der Umgebungsvariablen RELIEF_HA und wird nicht ausgegeben.
Aufruf: RELIEF_HA=… python3 messung_ha.py [Anzahl]
"""
import json, os, statistics, subprocess, sys, tempfile, time

from lampen import STECKER_WOERTER

HA = os.environ["RELIEF_HA"].rstrip("/")
ERLAUBT = {k.strip() for k in os.environ.get("RELIEF_MESS_LAMPEN", "").split(",") if k.strip()}


def ha(methode, pfad, daten=None):
    befehl = ["tresor", "http", "homeassistant", methode, HA + pfad]
    datei = None
    if daten is not None:
        datei = tempfile.NamedTemporaryFile("w", suffix=".json", delete=False)
        json.dump(daten, datei); datei.close(); os.chmod(datei.name, 0o600)
        befehl += ["-H", "Content-Type: application/json", "-d", "@" + datei.name]
    try:
        start = time.perf_counter()
        r = subprocess.run(["sg", "nova-tresor-nutzer", "-c", " ".join("'" + b.replace("'", "'\\''") + "'" for b in befehl)],
                           capture_output=True, text=True, timeout=30)
        dauer = (time.perf_counter() - start) * 1000
        d = json.loads(r.stdout)
        return d.get("status"), json.loads(d.get("inhalt") or "null"), dauer
    finally:
        if datei:
            os.unlink(datei.name)


def zeile(name, werte):
    if not werte:
        return f"{name}: keine Werte"
    return f"{name}: n={len(werte)} · Median {statistics.median(werte):.0f} ms · schnellster {min(werte):.0f} ms · langsamster {max(werte):.0f} ms"


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 10
    leer = []
    for _ in range(n):
        status, _, ms = ha("GET", "/api/")
        if status == 200:
            leer.append(ms)
    print(zeile("Leerlauf (Tresor + HA antwortet, ohne Lampe)", leer))
    status, zustand, ms = ha("GET", "/api/states")
    if status != 200:
        print("Zustände nicht lesbar, Status", status); return
    lampen = []
    for z in zustand:
        kennung, attr = z.get("entity_id", ""), z.get("attributes", {})
        if kennung not in ERLAUBT or not kennung.startswith("light.") or z.get("state") != "on":
            continue
        modi = attr.get("supported_color_modes")
        if not modi or modi == ["onoff"] or attr.get("brightness") is None or "entity_id" in attr:   # keine Stecker, keine Gruppen
            continue
        name = attr.get("friendly_name")
        if not isinstance(name, str) or any(w in (name + " " + kennung).lower() for w in STECKER_WOERTER):
            continue
        lampen.append(kennung)
    print(f"Zustände gelesen in {ms:.0f} ms · dimmbare Lampen, die gerade an sind: {len(lampen)}")
    if not lampen:
        print("Keine Lampe aus der festen Liste ist an → kein Schaltbefehl gesendet.")
        return
    schalten = []
    for i in range(n):
        status, _, ms = ha("POST", "/api/services/light/turn_on", {"entity_id": lampen[i % len(lampen)]})
        if status == 200:
            schalten.append(ms)
        time.sleep(0.3)
    print(zeile("Befehl „an“ an bereits leuchtende Lampe (Tresor + HA + Bridge bestätigt)", schalten))
    if leer and schalten:
        print(f"Anteil HA → Bridge → zurück (Median Befehl minus Median Leerlauf): {statistics.median(schalten) - statistics.median(leer):.0f} ms")


if __name__ == "__main__":
    main()
