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
print(len(liked),"liked, first",[x["Title"] for x in liked[:2]],"|",{p["Name"]:len(p["Tracks"]) for p in l("playlists.json")},"|",len(l("listening.json")),"plays |",s["Look"],s.get("PlayLook"),s["Taste"].get("UseSkips"),"|",len(s["SavedCollections"]),"saved")' "$A"; }

run looks "symbols:laptopcomputer.and.iphone,desktopcomputer,iphone,minus.circle;sync:x;page:;wait:1;shot:settings;page:sync;sync:x;wait:2;shot:sync;sync:asked;wait:1;shot:asked;tab:home;sync:x;wait:3;shot:home;list:0;wait:2;player:0;wait:2;shot:player;sync:open;wait:2;shot:remote;tall;wait:2;shot:remote-tall;close;set:Look=halftone;player:0;wait:2;shot:halftone;sync:open;wait:2;tall;wait:2;shot:halftone-remote;close;set:PlayLook=plain;player:0;wait:2;shot:halftone-plain;set:Look=glass;set:PlayLook=circle;wait:2;shot:glass-circle;close;set:PlayLook=auto;page:appearance;wait:1;scroll:900;wait:1;shot:appearance" 120

echo "== two phones"
ONE="$UDID"; TWO="$(xcrun simctl create "The other one" "$(xcrun simctl list devicetypes -j | python3 -c 'import json,sys; print([d["identifier"] for d in json.load(sys.stdin)["devicetypes"] if d["name"].startswith("iPhone")][-1])')")"
UDID="$TWO"; boot; put "$APP"; where "$TWO"; mkdir -p "$A"; printf '{"Welcomed":true,"Look":"halftone"}' > "$A/settings.json"
echo "one: $(many "$ONE")"
# (Each in its own shell: they have to run at once.)
(UDID="$ONE"; run one "nearsync:48701,48702;page:sync;wait:3;sync:pick;sync:until=up 1;wait:4;sync:like;sync:look=on;wait:6;shot:synced;tab:home;list:3;wait:3;sync:until=never heard" 75) > "$OUT/one-said.txt" 2>&1 & G=$!
(UDID="$TWO"; run two "nearsync:48702,48701;page:sync;wait:4;shot:asked;sync:yes;sync:until=up 1;wait:9;sync:tell;shot:synced;wait:4;sync:do=toggle;wait:1;sync:add;wait:2;sync:do=next;wait:2;sync:tell;tab:library;wait:2;shot:library;sync:bye;wait:2;sync:tell" 75) > "$OUT/two-said.txt" 2>&1
wait $G; cat "$OUT/one-said.txt" "$OUT/two-said.txt"; grep -h "yield: sync" "$OUT/one.txt" | sed 's/^/  one /'; grep -h "yield: sync" "$OUT/two.txt" | sed 's/^/  two /'
echo "one: $(many "$ONE")"; echo "two: $(many "$TWO")"
xcrun simctl shutdown "$TWO"; UDID="$ONE"

if [ -f "$HERE/sync-desktop.txt" ]; then
  echo "== with what the desktop says"
  swift build --product carry > "$OUT/carry-build.log" 2>&1 || { grep -E "error" "$OUT/carry-build.log" | sort -u | head -20; }
  C="$(swift build --show-bin-path)/carry"
  where "$UDID"; xcrun simctl uninstall "$UDID" "$ID"; put "$APP"; where "$UDID"; mkdir -p "$A"; printf '{"Welcomed":true,"Look":"halftone"}' > "$A/settings.json"
  "$C" sync 48801,48802 "$OUT/phone-says.txt" "$HERE/sync-desktop.txt" 50 > "$OUT/tool.txt" 2>&1 & G=$!
  run desktop "nearsync:48802,48801;page:sync;sync:until=near;wait:3;sync:yes;sync:until=up 1;wait:12;sync:tell;shot:synced;sync:like;sync:look=on;sync:add;sync:do=toggle;wait:3;sync:tell;tab:library;wait:2;shot:library;sync:open;wait:2;shot:remote" 60
  wait $G; cat "$OUT/tool.txt"; grep -h "yield: sync" "$OUT/desktop.txt"; many "$UDID"
fi
