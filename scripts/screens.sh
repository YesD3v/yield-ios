#!/bin/bash
# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# Runs Yield on an iPhone simulator with a made-up library and takes a picture wherever it says so:
#   screens.sh <Yield.app> <folder for the pictures> ["tab:library;wait:1;shot:library" ...]
# What can be asked is in App/State/Trying.swift. Songs play from two made-up files: YouTube doesn't answer GitHub's computers.
set -uo pipefail
APP="$1"; mkdir -p "$2"; OUT="$(cd "$2" && pwd)"; HERE="$(cd "$(dirname "$0")" && pwd)"; ID=com.yesd3v.yield

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
best = None
for r, l in json.load(sys.stdin)["devices"].items():
    if "iOS" not in r: continue
    v = tuple(int(p) for p in r.split("iOS-")[-1].split("-") if p.isdigit())
    for d in l:
        n = d["name"]
        if n.startswith("iPhone"):
            s = (v, "Pro" in n and "Max" not in n, n)
            if best is None or s > best[0]: best = (s, d["udid"], n, r)
print(best[1]); print(best[2], best[3], file=sys.stderr)')
[ -n "$UDID" ] || { echo "no iPhone simulator"; exit 1; }
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b > /dev/null
xcrun simctl ui "$UDID" appearance dark || true
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$UDID" "$APP" || exit 1

seed() {
  local d; d="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Library/Application Support/Yield"
  mkdir -p "$d/Offline"; cp "$HERE"/demo/*.json "$d/"; cp "$HERE"/demo/songs/* "$d/Offline/"
}
# Starts it with something to do, and takes the pictures it asks for.
run() {
  echo "== $1"
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1 || true
  ( xcrun simctl launch --console-pty "$UDID" "$ID" -try "$2" & echo $! > "$OUT/.pid"; wait ) 2>&1 | tr -d '\r' | while IFS= read -r line; do
    printf '%s\n' "$line" >> "$OUT/$1.txt"
    case "$line" in
      "yield: shot "*) xcrun simctl io "$UDID" screenshot "$OUT/$1-${line#yield: shot }.png" >/dev/null 2>&1; echo "  ${line#yield: shot }";;
      "yield: tried"*) xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1; break;;
      *rror*|*"yield: clock"*|*atal*) echo "  $line";;
    esac
  done &
  local w=$!; ( sleep "${3:-150}"; kill $w 2>/dev/null; xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1 ) & local t=$!
  wait $w 2>/dev/null; kill $t 2>/dev/null; true
}

seed
if [ -n "${3:-}" ]; then n=0; for one in "${@:3}"; do n=$((n+1)); run "try$n" "$one"; done; else
  PLAY="list:0;wait:3;clock:4"
  run glass "wait:2;shot:home;$PLAY;shot:home-playing;tab:explore;wait:4;shot:explore;tab:library;wait:1;shot:library;mine:Late nights;wait:2;shot:playlist;tab:search;wait:1;shot:search;player:0;wait:2;shot:player;player:1;wait:3;shot:lyrics;player:2;wait:2;shot:queue;sheet:sound;wait:2;shot:sound;close;wait:1;page:;wait:1;shot:settings;page:appearance;wait:1;shot:appearance;page:playback;wait:1;shot:playback;page:equalizer;wait:1;shot:equalizer;page:you;wait:2;shot:you;page:covers;wait:1;shot:covers;page:import;wait:1;shot:import;page:storage;wait:1;shot:storage;page:about;wait:1;shot:about;page:taste;wait:2;shot:taste" &
  wait $!
  run more "wait:2;artist:The Weeknd;wait:6;shot:artist;tab:home;mix:Discover Mix;wait:2;shot:mix;query:daft punk;wait:4;shot:results;sheet:list;wait:2;shot:new-list;sheet:update;wait:2;shot:update;sheet:theme;wait:2;shot:theme;sheet:sections;wait:2;shot:sections;close;wait:1;say:Added to “Late nights”;shot:notice;fail:Couldn't fetch “Levitating”: the server didn't answer;shot:trouble"
  run gapless "list:0;wait:3;clock:2;seek:37;wait:1;clock:14"
  run halftone "set:Look=halftone;set:ThemeId=rose;set:LookColorMode=theme;set:LookColor=#FFA3C4;wait:1;$PLAY;shot:home;tab:library;wait:1;shot:library;mine:Late nights;wait:2;shot:playlist;player:0;wait:2;shot:player;player:1;wait:3;shot:lyrics;close;page:appearance;wait:1;shot:appearance"
  run light "set:Look=glass;set:LookColorMode=cover;set:BackdropMode=album;set:LightMode=light;wait:1;$PLAY;shot:home;tab:library;wait:1;shot:library;mine:Late nights;wait:2;shot:playlist;close;page:;wait:1;shot:settings"
fi
find "$HOME/Library/Logs/DiagnosticReports" -name "Yield*" -newer "$APP" -exec cp {} "$OUT/" \; 2>/dev/null
rm -f "$OUT/.pid"; ls "$OUT"
