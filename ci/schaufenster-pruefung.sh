#!/bin/bash
# Vor jedem Push ins öffentliche Repo: nichts Verwertbares für Außenstehende.
# Sucht in allen Commits, die noch nicht veröffentlicht sind, und im aktuellen Stand nach Zugängen, Adressen, Hostnamen und Namen.
# Zusätzliche private Suchwörter (eins je Zeile) kommen aus der Datei in $SCHAUFENSTER_WOERTER – sie liegt nie im Repo.
set -u
cd "$(git rev-parse --show-toplevel)"
BASIS="${1:-schaufenster/relief}"
MUSTER='[a-z0-9-]+\.ts\.net|192\.168\.[0-9]+|(^|[^0-9.])10\.[0-9]+\.[0-9]+\.[0-9]+|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]+|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]+\.[0-9]+|BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{20,}|sk-ant-[A-Za-z0-9]|eyJ[A-Za-z0-9_-]{20,}|x-auth-token: *[A-Za-z0-9]{8}|/home/[a-z]+/|[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.(de|com|net|org)'
ERLAUBT='noreply@anthropic\.com|git@github\.com'
fehler=0
pruefe() {   # <Name> <Text auf stdin>
  treffer=$(grep -n -I -E -i -e "$MUSTER" | grep -v -E "$ERLAUBT" | head -5)
  if [ -n "$treffer" ]; then echo "TREFFER in $1:"; echo "$treffer" | cut -c1-160; fehler=1; fi
  if [ -n "${SCHAUFENSTER_WOERTER:-}" ] && [ -f "$SCHAUFENSTER_WOERTER" ]; then :; fi
}
commits=$(git rev-list "$BASIS"..HEAD 2>/dev/null | wc -l)
git diff "$BASIS"..HEAD 2>/dev/null | grep '^+' | pruefe "neue Zeilen seit $BASIS"
git grep -I -h -E -i -e "$MUSTER" HEAD -- . ':!ci/schaufenster-pruefung.sh' | grep -v -E "$ERLAUBT" | head -5 | { t=$(cat); [ -n "$t" ] && { echo "TREFFER im Stand:"; echo "$t" | cut -c1-160; exit 1; }; exit 0; } || fehler=1
git log "$BASIS"..HEAD --format='%an <%ae>%n%s%n%b' 2>/dev/null | pruefe "Commit-Texte"
if [ -n "${SCHAUFENSTER_WOERTER:-}" ] && [ -f "$SCHAUFENSTER_WOERTER" ]; then
  n=$( { git diff "$BASIS"..HEAD; git grep -I -h -e '' HEAD -- .; git log "$BASIS"..HEAD --format='%s%n%b'; } 2>/dev/null | grep -c -i -w -F -f "$SCHAUFENSTER_WOERTER")
  [ "$n" -gt 0 ] && { echo "TREFFER: $n Zeilen mit privaten Wörtern"; fehler=1; }
  echo "Private Wörterliste geprüft ($(wc -l < "$SCHAUFENSTER_WOERTER") Wörter)."
else
  echo "HINWEIS: keine private Wörterliste angegeben."
fi
[ $fehler -eq 0 ] && echo "Schaufenster-Prüfung: sauber ($commits neue Commits, Stand $(git rev-parse --short HEAD))." || echo "Schaufenster-Prüfung: NICHT pushen."
exit $fehler
