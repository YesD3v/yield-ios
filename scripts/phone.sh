# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# An iPhone simulator with a made-up library, for screens.sh and bench.sh. Songs play from two made-up files: YouTube doesn't answer GitHub's
# computers.
ID=com.yesd3v.yield; HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The newest iPhone Pro there is.
pick() {
  xcrun simctl list devices available -j | python3 -c '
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
if best: print(best[1]); print(best[2], best[3], file=sys.stderr)'
}
boot() {
  xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" -b > /dev/null
  xcrun simctl ui "$UDID" appearance dark
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
}
put() { xcrun simctl install "$UDID" "$1"; }
seed() {
  local d; d="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Library/Application Support/Yield"
  mkdir -p "$d/Offline"; cp "$HERE"/demo/*.json "$d/"; cp "$HERE"/demo/songs/* "$d/Offline/"
}
# Starts it with something to do (App/State/Trying.swift), and takes the pictures it asks for:  run <name> "tab:library;wait:1;shot:library" [seconds]
run() {
  echo "== $1"
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1
  local start=$SECONDS raw DATA; raw="$(mktemp)"; DATA="$(xcrun simctl get_app_container "$UDID" "$ID" data)"
  xcrun simctl launch --console-pty "$UDID" "$ID" -try "$2" > "$raw" 2>&1 & local p=$!
  local n=0 line
  while [ $((SECONDS - start)) -lt "${3:-150}" ]; do
    while IFS= read -r line; do
      n=$((n + 1)); line="${line%$'\r'}"; printf '%s\n' "$line" >> "$OUT/$1.txt"
      case "$line" in
        "yield: shot "*) xcrun simctl io "$UDID" screenshot "$OUT/$1-${line#yield: shot }.png" >/dev/null 2>&1; mkdir -p "$DATA/tmp"; touch "$DATA/tmp/took"; echo "  ${line#yield: shot }";;
        "yield: tried"*) break 2;;
        *rror*|*"yield: clock"*|*atal*) echo "  $line";;
      esac
    done < <(tail -n +$((n + 1)) "$raw")
    kill -0 $p 2>/dev/null || { echo "  it closed by itself"; break; }
    sleep 0.15
  done
  echo "  took $((SECONDS - start)) s"
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1; kill $p 2>/dev/null; wait $p 2>/dev/null
}
# Why it closed: the reports that are newer than this file, in short.
crashes() {
  find "$HOME/Library/Logs/DiagnosticReports" -name "Yield*.ips" -newer "$1" 2>/dev/null | while read -r f; do python3 - "$f" <<'P'
import json, sys
t = open(sys.argv[1]).read(); d = json.loads(t[t.index("\n"):])
print("crashed:", d.get("exception"), d.get("termination", {}).get("reasons"), d.get("asi"))
im = d["usedImages"]
for name, frames in [("exception", d.get("lastExceptionBacktrace") or []), ("thread", next((x["frames"] for x in d["threads"] if x.get("triggered")), []))]:
    for f in frames[:28]: print("  ", name, im[f["imageIndex"]].get("name"), f.get("symbol", hex(f["imageOffset"])), f.get("sourceFile", ""), f.get("sourceLine", ""))
P
  done
}
