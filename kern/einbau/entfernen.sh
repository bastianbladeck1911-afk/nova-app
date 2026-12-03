#!/bin/bash
# Nimmt den Butler-Kern wieder heraus. Daten in ~/.local/share/nova-kern bleiben liegen.
set -u
systemctl --user disable --now nova-kern.service 2>/dev/null
rm -f "$HOME/.config/systemd/user/nova-kern.service"
systemctl --user daemon-reload
tailscale serve --set-path /kern off 2>/dev/null || true
echo "Butler-Kern entfernt."
