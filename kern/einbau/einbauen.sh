#!/bin/bash
# Baut den Butler-Kern als Benutzerdienst ein. Stört keinen laufenden Dienst: eigener Port, eigene Daten.
# Voraussetzung: ~/.config/nova-kern/umgebung mit KERN_HA=<Adresse von Home Assistant> (Rechte 600).
# Rückweg: kern/einbau/entfernen.sh
set -eu
HIER="$(cd "$(dirname "$0")/.." && pwd)"
ZIEL="$HOME/.local/share/nova-kern"
UMGEBUNG="$HOME/.config/nova-kern/umgebung"
test -f "$UMGEBUNG" || { echo "Es fehlt $UMGEBUNG (KERN_HA=…)"; exit 1; }
chmod 600 "$UMGEBUNG"
( cd "$HIER" && python3 -m unittest discover -s tests >/dev/null 2>&1 ) || { echo "Tests schlagen fehl – kein Einbau"; exit 1; }
mkdir -p "$ZIEL/app" "$HOME/.config/systemd/user"
chmod 700 "$ZIEL"
if [ -d "$ZIEL/app" ] && [ -n "$(ls -A "$ZIEL/app")" ]; then rm -rf "$ZIEL/app.vorher"; cp -a "$ZIEL/app" "$ZIEL/app.vorher"; fi
install -m 0644 "$HIER"/kern.py "$HIER"/absicht.py "$HIER"/sperre.py "$HIER"/budget.py "$HIER"/temperatur.py "$HIER"/stufe2.py "$HIER"/schnell.py "$HIER"/morgen.py "$HIER"/lab.py "$HIER"/bildschirm.py "$HIER"/lab_handel.py "$HIER"/lab_markt.py "$ZIEL/app/"
install -m 0644 "$HIER/einbau/nova-kern.service" "$HOME/.config/systemd/user/nova-kern.service"
systemctl --user daemon-reload
systemctl --user enable --now nova-kern.service
systemctl --user restart nova-kern.service
sleep 3
systemctl --user is-active nova-kern.service
curl -s -m 10 "http://127.0.0.1:${KERN_PORT:-8795}/kern/gesund" && echo
