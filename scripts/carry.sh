# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# The app on a simulator, and a program on the same computer: everything goes over to that one, and back to an app that was just installed.
# Then a proxy with a password, a lossless file, and surround.   Part of screens.sh (`try` = carry).
T="$(mktemp -d)"
where() { D="$(xcrun simctl get_app_container "$UDID" "$ID" data)"; A="$D/Library/Application Support/Yield"; }
where
swift build --product carry > "$OUT/carry-build.log" 2>&1 || { grep -E "error" "$OUT/carry-build.log" | sort -u | head -20; }
C="$(swift build --show-bin-path)/carry"
many() { python3 -c 'import json,sys; print(*[len(json.load(open(sys.argv[1]+"/"+f))) for f in ("liked.json","playlists.json","listening.json")])' "$A"; }

echo "the app has (liked, playlists, plays): $(many)"
"$C" get 48442,48441 "$T/all.json" > "$OUT/get.txt" 2>&1 & G=$!
run sends "near:48441,48442;page:;wait:1;shot:settings;page:carry;wait:2;shot:carry;carry:send;carry:until=found;wait:1;shot:found;carry:pick;carry:until=met;shot:met;carry:until=sent;wait:1;shot:sent;carry:lost;wait:1;shot:lost" 90; wait $G 2>/dev/null; cat "$OUT/get.txt"

echo "an app that was just installed:"
xcrun simctl uninstall "$UDID" "$ID"; put "$APP"; where; mkdir -p "$A"; printf '{"Welcomed":true,"Look":"halftone"}' > "$A/settings.json"
(for _ in 1 2; do "$C" give 48442,48441 "$T/all.json"; done) > "$OUT/give.txt" 2>&1 & G=$!
run gets "near:48441,48442;wait:2;page:carry;wait:1;carry:receive;wait:1;shot:waiting;carry:until=asked;wait:1;shot:asked;carry:yes;carry:until=here;wait:2;shot:here;wait:1;carry:no;wait:2;shot:undone;carry:receive;carry:until=asked;carry:yes;carry:until=here;carry:yes;tab:library;wait:3;shot:library" 90; wait $G 2>/dev/null; cat "$OUT/give.txt"
echo "now it has: $(many)"; python3 - "$T/all.json" "$A" <<'P'
import json, sys
p, a = json.load(open(sys.argv[1])), sys.argv[2]
def keys(l): return [(s.get("SpotifyId"), s["Title"], s["Artist"]) for s in l]
print("the same songs:", keys(p["library"]["liked"]) == keys(json.load(open(a + "/liked.json"))), "| the same lists:", sorted(x["Id"] for x in p["library"]["playlists"]) == sorted(x["Id"] for x in json.load(open(a + "/playlists.json"))), "| look:", json.load(open(a + "/settings.json"))["Look"])
P
"$C" give 48442,48441 "$T/all.json" > "$OUT/again.txt" 2>&1 & G=$!
run again "near:48441,48442;wait:2;page:carry;carry:receive;carry:until=asked;carry:yes;carry:until=here;wait:1;shot:nothing-new;carry:no;wait:2;carry:until=rest" 90; wait $G 2>/dev/null
echo "after the second time and taking it back: $(many)"

echo "through a proxy:"
python3 "$HERE/proxy.py" 8899 me secret > "$OUT/proxy-heard.txt" 2>&1 & G=$!; sleep 1
run proxy "proxy:http://me:secret@127.0.0.1:8899;proxy:socks5://me:secret@127.0.0.1:8899;proxy:socks5://me:wrong@127.0.0.1:8899;proxy:http://127.0.0.1:9;page:connection;wait:2;shot:connection;proxy:" 90
grep "yield: proxy" "$OUT/proxy.txt"; kill $G; cat "$OUT/proxy-heard.txt"
# (The first two have to answer, and be heard. The next two may not get anywhere: a wrong password, and nobody there.)

echo "files of one's own:"
python3 - "$D/Documents" <<'P'
import math, os, struct, sys, wave
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
def make(name, rate, seconds, channels, at):
    with wave.open(os.path.join(d, name), "wb") as w:
        w.setnchannels(channels); w.setsampwidth(2); w.setframerate(rate)
        one = b"".join(struct.pack("<h", int(9000 * math.sin(2 * math.pi * 440 * i / rate)) if c == at else 0) for i in range(rate) for c in range(channels))
        for _ in range(seconds): w.writeframes(one)
make("Nobody - In the middle.wav", 48000, 12, 6, 2)
make("Kanye West - Flashing Lights.wav", 8000, 237, 1, 0)
P
afconvert -f m4af -d aac -l MPEG_5_1_D "$D/Documents/Nobody - In the middle.wav" "$D/Documents/Nobody - Surround AAC.m4a" 2>&1 | head -2
run files "rescan;own:In the middle;wait:3;clock:2;own:Surround AAC;wait:3;clock:2;set:Lossless=true;rescan;list:0;wait:3;clock:2;player:1;wait:2;shot:lossless;close;page:playback;wait:1;scroll:1500;wait:1;shot:playback" 90
