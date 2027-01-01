# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# An iPhone simulator with a made-up library, for screens.sh and bench.sh. Songs play from two made-up files: YouTube doesn't answer GitHub's
# computers.
ID=com.yesd3v.yield; HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Not longer than this, so that nothing that hangs keeps the rest waiting:  limit <seconds> <command> ...
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
# The newest iPhone Pro there is. (pick <id>: another one than this.)
pick() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
best, no = None, (sys.argv + [""])[1]
for r, l in json.load(sys.stdin)["devices"].items():
    if "iOS" not in r: continue
    v = tuple(int(p) for p in r.split("iOS-")[-1].split("-") if p.isdigit())
    for d in l:
        n = d["name"]
        if n.startswith("iPhone") and d["udid"] != no:
            s = (v, "Pro" in n and "Max" not in n, n)
            if best is None or s > best[0]: best = (s, d["udid"], n, r)
if best: print(best[1]); print(best[2], best[3], file=sys.stderr)' "${1:-}"
}
boot() {
  local i
  for i in 1 2 3; do
    limit 60 xcrun simctl boot "$UDID" 2>/dev/null; limit 200 xcrun simctl bootstatus "$UDID" -b > /dev/null && break
    echo "the phone doesn't start ($i)"; limit 60 xcrun simctl shutdown "$UDID"
  done
  xcrun simctl ui "$UDID" appearance dark
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
}
put() { limit 120 xcrun simctl install "$UDID" "$1" || limit 120 xcrun simctl install "$UDID" "$1"; }
seed() {
  local d; d="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Library/Application Support/Yield"
  mkdir -p "$d/Offline"; cp "$HERE"/demo/*.json "$d/"; cp "$HERE"/demo/songs/* "$d/Offline/"; cp -R "$HERE"/demo/lyrics "$HERE"/demo/pages "$d/"
  # (For pictures that other people see.)
  [[ "${AS:-}" = -pics* ]] && cp -R "$HERE"/demo-pics/* "$d/"
  true
}
# Starts it with something to do (App/State/Trying.swift), and takes the pictures it asks for:  run <name> "tab:library;wait:1;shot:library" [seconds]
run() {
  echo "== $1"
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1
  local start=$SECONDS raw DATA; raw="$(mktemp)"; DATA="$(xcrun simctl get_app_container "$UDID" "$ID" data)"
  xcrun simctl launch --console-pty "$UDID" "$ID" -try "$2" > "$raw" 2>&1 & local p=$!
  local n=0 line looks=()
  while [ $((SECONDS - start)) -lt "${3:-150}" ]; do
    while IFS= read -r line; do
      n=$((n + 1)); line="${line%$'\r'}"; printf '%s\n' "$line" >> "$OUT/$1.txt"
      case "$line" in
        "yield: shot "*) for _ in 1 2 3; do limit 25 xcrun simctl io "$UDID" screenshot "$OUT/$1-${line#yield: shot }.png" >/dev/null 2>&1 && break; done; mkdir -p "$DATA/tmp"; touch "$DATA/tmp/took"; echo "  ${line#yield: shot }";;
        "yield: sample "*) set -- "$1" "$2" "${3:-150}" ${line#yield: sample }; sudo sample "$(pgrep -f 'Yield.app/Yield' | head -1)" "${5:-5}" 1 -mayDie -file "$OUT/$1-$4-sample.txt" > "$OUT/$1-$4-said.txt" 2>&1 & looks+=($!);;
        "yield: beat "*) echo "  ${line#yield: }";;
        "yield: tried"*) break 2;;
        *rror*|*"yield: clock"*|*atal*) echo "  $line";;
      esac
    done < <(tail -n +$((n + 1)) "$raw")
    kill -0 $p 2>/dev/null || { echo "  it closed by itself"; break; }
    sleep 0.15
  done
  echo "  took $((SECONDS - start)) s"
  # (It takes its time to write down what it saw.)
  for line in ${looks[@]+"${looks[@]}"}; do for _ in $(seq 60); do ps -p "$line" > /dev/null || break; sleep 1; done; done
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1; kill $p 2>/dev/null; wait $p 2>/dev/null
}
# The tests that touch the screen (Touch/), filmed; what came of them, and the pictures they took.   touch_it <name> [TouchTests/testOne ...]
touch_it() {
  local as="$1"; shift; echo "== $as"
  local r="$OUT/$as.xcresult" d film only=() one start=$SECONDS; d="$(mktemp -d)"
  for one in "$@"; do only+=("-only-testing:Touch/$one"); done
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1
  # (Not through limit(): the signal that ends the film has to reach the one who films.)
  (exec perl -e 'alarm shift; exec @ARGV' 480 xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/$as.mp4") >/dev/null 2>&1 & film=$!
  limit 420 xcodebuild test-without-building -test-timeouts-enabled YES -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 240 -collect-test-diagnostics never -project Yield.xcodeproj -scheme Touch -destination "id=$UDID" -derivedDataPath build-sim -resultBundlePath "$r" ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO ${only[@]+"${only[@]}"} > "$OUT/$as.log" 2>&1
  kill -INT $film 2>/dev/null; for one in $(seq 40); do kill -0 $film 2>/dev/null || break; sleep 0.5; done; kill -9 $film 2>/dev/null; wait $film 2>/dev/null
  cat "$(xcrun simctl get_app_container "$UDID" "$ID" data)/tmp/beat.txt" 2>/dev/null | sed "s/^/  beat /"
  grep -E "Test Case .*(passed|failed)|error: |fatal" "$OUT/$as.log" | sed "s#$PWD/##" | sort -u | head -60
  grep -q "Test Case .*started" "$OUT/$as.log" || tail -4 "$OUT/$as.log" | cut -c1-300
  echo "  took $((SECONDS - start)) s"; grep -E "^ +t = " "$OUT/$as.log" | cut -c1-150 | tail -160 > "$OUT/$as-steps.txt"
  limit 60 xcrun xcresulttool export attachments --path "$r" --output-path "$d" > /dev/null 2>&1
  python3 - "$d" "$OUT" "$as" <<'P'
import json, os, re, shutil, sys
d, out, name = sys.argv[1:]
m = os.path.join(d, "manifest.json")
for t in json.load(open(m)) if os.path.exists(m) else []:
    for a in t.get("attachments", []):
        n = re.sub(r"_\d+_[0-9A-F-]{36}", "", a.get("suggestedHumanReadableName", a["exportedFileName"]))
        if n.endswith(".png"): shutil.copy(os.path.join(d, a["exportedFileName"]), os.path.join(out, name + "-" + re.sub(r"[^A-Za-z0-9.-]+", "-", n)))
P
}
# The phone's Home Screen, with whatever widgets are on it, while Yield plays behind it.   behind <name> "list:0;seek:91"
behind() {
  echo "== $1"
  xcrun simctl uninstall "$UDID" com.yesd3v.yield.touch.xctrunner >/dev/null 2>&1
  xcrun simctl launch --terminate-running-process "$UDID" "$ID" -try "$2" >/dev/null 2>&1; sleep 9
  # (Opening another app and closing it leads to the Home Screen, to the page that app is on: the second one, where widgets are put.)
  xcrun simctl launch "$UDID" com.apple.MobileAddressBook >/dev/null 2>&1; sleep 4; xcrun simctl terminate "$UDID" com.apple.MobileAddressBook >/dev/null 2>&1; sleep 7
  limit 20 xcrun simctl io "$UDID" screenshot "$OUT/$1.png" >/dev/null 2>&1; echo "  ${1}"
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
