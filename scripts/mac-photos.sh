#!/bin/bash
# Fotografiert die Mac-App nach docs/design/app/mac-*.png, nur ihre eigenen Fenster und nur mit erfundenen Listen.
# Vorher `make mac-build`. Der Bildschirm muss entsperrt sein und das Terminal Bildschirme aufnehmen dürfen.
set -u
cd "$(dirname "$0")/.."
app=build/Build/Products/Debug/Marktstand.app/Contents/MacOS/Marktstand
log=$(mktemp)
failed=0

# shoot <Name> <Fenster: 1 = zuerst geöffnet, 2 = danach> <Skript> [Argumente]
shoot() {
  local name=$1 number=$2 script=$3; shift 3
  "$app" -testStore Foto -resetStore YES -samplePrices YES -AppleLanguages "(de)" -AppleLocale de_DE -ApplePersistenceIgnoreState YES \
    -script "$script; wait 1200; windows; dump; wait 8000; quit" "$@" >"$log" 2>&1 &
  local pid=$!
  # AeroSpace gäbe dem Fenster sonst eine eigene Größe.
  if command -v aerospace >/dev/null; then
    for _ in $(seq 40); do grep -q '^WINDOW' "$log" && break; sleep 0.1; done
    aerospace layout floating --window-id "$(awk '/^WINDOW/ && !/StatusBar/ { print $2; exit }' "$log")"
  fi
  for _ in $(seq 60); do grep -q '^DUMP' "$log" && break; sleep 0.5; done
  local id
  id=$(awk '/^WINDOW/ && !/StatusBar/ { print $2 }' "$log" | sort -nu | sed -n "${number}p")
  screencapture -x -o -l "$id" "docs/design/app/mac-$name.png" || { echo "Fehlt: $name"; failed=1; }
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
}

shoot liste-gross 1 "focus list" -sample gross -windowSize 1120x780 -appearance light
shoot liste-dicht-dunkel 1 "focus list" -sample dicht -windowSize 1280x860 -appearance dark
shoot inspector 1 "focus list; select Tomaten" -sample gross -windowSize 1280x860 -appearance light -inspector YES
shoot inspector-dunkel 1 "focus list; select Milch" -sample dicht -windowSize 1280x860 -appearance dark -inspector YES
shoot eingabe 1 "focus entry; wait 300; type 2 l mil" -sample gross -windowSize 1120x780 -appearance light
shoot fenster-klein 1 "focus list" -sample gross -windowSize 700x560 -appearance light
shoot leer 1 "focus list" -sample leer -windowSize 1120x780 -appearance light
shoot schnellfenster 2 "quick; wait 800; type 2 l mil" -sample gross -windowSize 1120x780 -appearance light
shoot menueleiste 2 "menubarContent" -sample dicht -windowSize 1120x780 -appearance light
shoot einstellungen 2 "settings 2" -sample gross -windowSize 1120x780 -appearance light
rm -f "$log"
exit $failed
