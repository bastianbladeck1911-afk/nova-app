#!/bin/bash
# Bildprobe: die App im Simulator starten und fotografieren – mit echter Gerätemaske (Sicherheitszonen, Dynamic Island).
# Aufruf: ci/bildprobe.sh <Relief.app> <Zielordner> [<ReliefUhr.app>]
set -u
APP="$1"; AUS="$2"; UHR="${3:-}"
mkdir -p "$AUS"
KENNUNG=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
FEHLER=0

waehle() {   # <Plattform> <Wunschname>… → Kennung des ersten passenden Simulators
  xcrun simctl list devices available --json | python3 -c '
import json, sys
plattform, wunsch = sys.argv[1], sys.argv[2:]
pools = json.load(sys.stdin)["devices"]
alle = [(rt, g) for rt, pool in pools.items() if "." + plattform + "-" in rt for g in pool if g.get("isAvailable")]
alle.sort(key=lambda t: [int(z) for z in t[0].rsplit(plattform + "-", 1)[1].split("-") if z.isdigit()], reverse=True)
for w in wunsch:
    for rt, g in alle:
        if g["name"] == w:
            print(g["udid"]); sys.exit(0)
for w in wunsch:
    for rt, g in alle:
        if g["name"].startswith(w.split()[0]):
            print(g["udid"]); sys.exit(0)
sys.exit(1)' "$@"
}

mitfrist() { # <Sekunden> <Befehl…> – bricht ab, wenn der Befehl hängt (manche Simulatoren starten auf dem Baurechner nie)
  local frist="$1"; shift
  "$@" & local p=$!
  ( sleep "$frist"; kill "$p" 2>/dev/null ) & local w=$!
  wait "$p"; local r=$?
  kill "$w" 2>/dev/null
  return $r
}

starte() {   # <Gerät> – gibt 1 zurück, wenn der Simulator nicht in vier Minuten startet
  xcrun simctl boot "$1" 2>/dev/null
  mitfrist 240 xcrun simctl bootstatus "$1" -b >/dev/null || { echo "HINWEIS: Simulator startet nicht"; xcrun simctl shutdown "$1" 2>/dev/null; return 1; }
  xcrun simctl status_bar "$1" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null
}

foto() {     # <Gerät> <Name> <Ansicht> <light|dark> <Uhrzeit>
  xcrun simctl ui "$1" appearance "$4"
  xcrun simctl terminate "$1" "$KENNUNG" 2>/dev/null
  sleep 1
  xcrun simctl launch "$1" "$KENNUNG" -ansicht "$3" -uhrzeit "$5" -still 1 -beispiel 1 ${6:+-zuhoeren "$6"} || { echo "FEHLER: Start $2 $3"; FEHLER=1; return; }
  sleep "${WARTEN:-7}"
  if ! pgrep -f "Relief.app/Relief" >/dev/null; then echo "FEHLER: App läuft nicht ($2 $3 $4)"; FEHLER=1; fi
  xcrun simctl io "$1" screenshot --mask=black "$AUS/$2-$3-$4${6:+-zuhoeren}.png" || FEHLER=1
  local ablage; ablage=$(xcrun simctl get_app_container "$1" "$KENNUNG" data 2>/dev/null)
  echo "$2 $3 $4: $(cat "$ablage/Documents/wandstatus.txt" 2>/dev/null || echo 'kein Wandstatus')" | tee -a "$AUS/wandstatus.txt"
}

# iPhone: Heute und Zuhause, hell und dunkel
IPHONE=$(waehle iOS "iPhone 17 Pro" "iPhone 16 Pro" "iPhone") || { echo "FEHLER: kein iPhone-Simulator"; exit 1; }
echo "iPhone: $(xcrun simctl list devices | grep "$IPHONE" | head -1)"
starte "$IPHONE" || exit 1
xcrun simctl install "$IPHONE" "$APP" || exit 1
WARTEN=14 foto "$IPHONE" iphone heute light 09:10
foto "$IPHONE" iphone heute dark 09:10
foto "$IPHONE" iphone zuhause light 09:10
foto "$IPHONE" iphone zuhause dark 20:30
foto "$IPHONE" iphone auftraege dark 20:30
foto "$IPHONE" iphone chat light 15:30
foto "$IPHONE" iphone heute dark 20:30 "Licht im Wohnen aus"
foto "$IPHONE" iphone heute light 09:10 "Licht im Wohnen aus"
xcrun simctl shutdown "$IPHONE"

# iPad: eine Spalte in der Mitte
if IPAD=$(waehle iOS "iPad Pro 11-inch (M5)" "iPad Pro 11-inch (M4)" "iPad"); then
  echo "iPad: $(xcrun simctl list devices | grep "$IPAD" | head -1)"
  if starte "$IPAD" && xcrun simctl install "$IPAD" "$APP"; then
    WARTEN=14 foto "$IPAD" ipad heute dark 09:10; foto "$IPAD" ipad zuhause light 09:10
  else
    echo "HINWEIS: iPad-Bild entfällt"
  fi
  xcrun simctl shutdown "$IPAD" 2>/dev/null
else
  echo "HINWEIS: kein iPad-Simulator, iPad-Bild entfällt"
fi

# Uhr: nur wenn ein Uhr-Simulator da ist
if [ -n "$UHR" ] && [ -d "$UHR" ] && WATCH=$(waehle watchOS "Apple Watch Ultra 3 (49mm)" "Apple Watch Ultra 2 (49mm)" "Apple"); then
  echo "Uhr: $(xcrun simctl list devices | grep "$WATCH" | head -1)"
  UK=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$UHR/Info.plist")
  if starte "$WATCH" && xcrun simctl install "$WATCH" "$UHR" && xcrun simctl launch "$WATCH" "$UK"; then
    sleep 10; xcrun simctl io "$WATCH" screenshot --mask=black "$AUS/uhr.png" || echo "HINWEIS: Uhr-Bild misslungen"
  else
    echo "HINWEIS: Uhr-App ließ sich im Simulator nicht starten"
  fi
  xcrun simctl shutdown "$WATCH"
else
  echo "HINWEIS: kein Uhr-Simulator, Uhr-Bild entfällt"
fi

ls -la "$AUS"
exit $FEHLER
