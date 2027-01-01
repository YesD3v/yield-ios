# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# Device Sync: its pictures, then two phones that are attached to each other, and then the app with a program that says what the desktop app says
# (Tools/Carry, scripts/sync-desktop.txt).   Part of screens.sh (`try` = sync).
where() { D="$(xcrun simctl get_app_container "$1" "$ID" data)"; A="$D/Library/Application Support/Yield"; }
many() { where "$1"; python3 -c '
import json,sys
a=sys.argv[1]
l=lambda f: json.load(open(a+"/"+f))
s=l("settings.json"); liked=l("liked.json")
print(len(liked),"liked, first",[x["Title"] for x in liked[:2]],"|",{p["Name"]:len(p["Tracks"]) for p in l("playlists.json")},"|",len(l("listening.json")),"plays |",s["Look"],s.get("PlayLook"),(s.get("Taste") or {}).get("UseSkips"),"|",len(s.get("SavedCollections") or []),"saved")' "$A"; }

[ -n "${ONLY:-}" ] || run looks "nearsync:48901,48902;symbols:laptopcomputer.and.iphone,desktopcomputer,iphone,minus.circle;sync:x;page:;wait:1;shot:settings;page:sync;sync:x;wait:2;shot:sync;sync:asked;wait:1;shot:asked;tab:home;sync:x;wait:3;shot:home;list:0;wait:2;player:0;wait:2;shot:player;sync:drive;wait:2;shot:remote;tall;wait:2;shot:remote-tall;close;set:Look=halftone;player:0;wait:2;shot:halftone;sync:drive;wait:2;tall;wait:2;shot:halftone-remote;close;set:PlayLook=plain;player:0;wait:2;shot:halftone-plain;set:Look=glass;set:PlayLook=circle;wait:2;shot:glass-circle;close;set:PlayLook=auto;page:appearance;wait:1;scroll:900;wait:1;shot:appearance" 120

echo "== two phones"
ONE="$UDID"; TWO="$(pick "$ONE")"
where "$ONE"; rm -f "$A/devices.json" "$A/ledger.json" "$A/before-sync.json" # (the ones it pretended to know)
UDID="$TWO"; boot; put "$APP"; where "$TWO"; mkdir -p "$A"; printf '{"Welcomed":true,"Look":"halftone"}' > "$A/settings.json"
echo "one: $(many "$ONE")"
# (Each in its own shell: they have to run at once.)
(UDID="$ONE"; run one "nearsync:48701,48702;page:sync;sync:until=near 1;sync:until=near 1;sync:until=near 1;sync:pick;sync:until=up 1;wait:4;sync:like;sync:look=on;wait:6;shot:synced;tab:home;list:3;wait:3;sync:until=never heard;sync:until=never heard" 200) > "$OUT/one-said.txt" 2>&1 & G=$!
(UDID="$TWO"; run two "nearsync:48702,48701;page:sync;sync:until=asks;sync:until=asks;sync:until=asks;shot:asked;sync:yes;sync:until=up 1;wait:9;sync:tell;shot:synced;wait:4;sync:control;wait:2;sync:tell;sync:far=toggle;wait:1;sync:far=queue;wait:2;sync:far=next;wait:2;sync:tell;sync:far=list;wait:2;sync:tell;player:0;wait:3;shot:controls;close;sync:phone;wait:1;sync:tell;sync:bye;wait:2;sync:tell" 200) > "$OUT/two-said.txt" 2>&1
wait $G; cat "$OUT/one-said.txt" "$OUT/two-said.txt"; grep -h "yield: sync" "$OUT/one.txt" | sed 's/^/  one /'; grep -h "yield: sync" "$OUT/two.txt" | sed 's/^/  two /'
echo "one: $(many "$ONE")"; echo "two: $(many "$TWO")"
xcrun simctl shutdown "$TWO"; UDID="$ONE"

if [ -f "$HERE/sync-desktop.txt" ]; then
  echo "== with what the desktop says"
  swift build --product carry > "$OUT/carry-build.log" 2>&1 || { grep -E "error" "$OUT/carry-build.log" | sort -u | head -20; }
  C="$(swift build --show-bin-path)/carry"
  where "$UDID"; xcrun simctl uninstall "$UDID" "$ID"; put "$APP"; where "$UDID"; mkdir -p "$A"; printf '{"Welcomed":true,"Look":"halftone"}' > "$A/settings.json"
  "$C" sync 48801,48802 "$OUT/phone-says.txt" "$HERE/sync-desktop.txt" 70 > "$OUT/tool.txt" 2>&1 & G=$!
  run desktop "nearsync:48802,48801;page:sync;wait:5;sync:yes;sync:until=up 1;wait:12;sync:tell;shot:synced;sync:like;sync:look=on;sync:add;sync:do=toggle;wait:3;sync:tell;tab:library;wait:2;shot:library;wait:12;sync:tell;wait:5;sync:tell;wait:4;sync:tell" 90
  wait $G; cat "$OUT/tool.txt"; grep -h "yield: sync" "$OUT/desktop.txt"; many "$UDID"
fi
