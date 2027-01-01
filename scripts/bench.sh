#!/bin/bash
# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# A build computer that stays for a while: it builds Yield, takes the pictures scripts/show.txt asks for, sends them to the branch "mac-shows",
# and does it again when something new was pushed. A line "stop" in show.txt sends it home.   bench.sh <minutes to stay> [name]
# With a name it's one of several: it does what scripts/show-<name>.txt says, and sends it to "mac-shows-<name>".
set -uo pipefail
END=$((SECONDS + 60 * ${1:-15})); AS="${2:+-$2}"; ROOT="$PWD"; . scripts/phone.sh
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
note() { echo "[$((SECONDS / 60)):$(printf %02d $((SECONDS % 60)))] $*" | tee -a "$OUT/says.txt"; }
send() {
  local d f j; d="$(mktemp -d)"; sudo chmod -R a+rwX "$OUT" 2>/dev/null; cp "$OUT"/*.txt "$d/" 2>/dev/null
  for f in "$OUT"/*.png; do [ -f "$f" ] || continue; j="${f%.png}.jpg"; [ -f "$j" ] || sips -s format jpeg -s formatOptions 82 -Z 1500 "$f" --out "$j" > /dev/null 2>&1; done
  # (The ones for the website as they are.)
  if [ "$AS" = -pics ] || [ "$AS" = -pics2 ]; then cp "$OUT"/*.png "$d/" 2>/dev/null; else cp "$OUT"/*.jpg "$d/" 2>/dev/null; fi
  # (GitHub takes nothing above 100 MB.)
  find "$OUT" -name "*.mp4" -size -95M -exec cp {} "$d/" \;
  (cd "$d" && git init -q && git add . && git -c user.name=mac -c user.email=mac@localhost commit -qm "$(git -C "$ROOT" rev-parse --short HEAD)" && git push -qf "https://x-access-token:$GITHUB_TOKEN@github.com/$GITHUB_REPOSITORY" "HEAD:refs/heads/mac-shows$AS")
}
# "speed" measures, so it's built the way the released one is.
FAST=""; [[ "$AS" = -speed* ]] && FAST="SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule GCC_OPTIMIZATION_LEVEL=s"
defaults write com.apple.dt.Xcode IDEBuildingContinueBuildingAfterErrors -bool YES
UDID=$(pick 2> .phone); PHONE=$(cat .phone); [ -n "$UDID" ] || { echo "no iPhone simulator"; exit 1; }
[ -f .booted ] || (boot > /dev/null 2>&1; touch .booted) &
command -v xcodegen > /dev/null || { curl -sL https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip -o /tmp/x.zip && unzip -qo /tmp/x.zip -d /tmp && export PATH="/tmp/xcodegen/bin:$PATH"; }
command -v xcodegen > /dev/null || brew install xcodegen > /dev/null
while :; do
  OUT="$ROOT/shots/$(git rev-parse --short HEAD)"; mkdir -p "$OUT"; note "$(git rev-parse --short HEAD) on $PHONE"
  xcodegen generate > /dev/null 2>> "$OUT/says.txt"
  # (Built together with the touch tests where there are some, so that they don't have to wait for it again.)
  WHAT="-scheme Yield build"; grep -q "^touch" "scripts/show$AS.txt" && WHAT="-scheme Touch build-for-testing"
  if xcodebuild -project Yield.xcodeproj -configuration Debug -destination "id=$UDID" -derivedDataPath build-sim ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO $FAST $WHAT > build-sim.log 2>&1; then
    note "built"; grep -E "warning:" build-sim.log | sort -u | head -30 > "$OUT/warnings.txt"; send
    while [ ! -f .booted ]; do sleep 1; done
    note "the phone is on"; send
    if put build-sim/Build/Products/Debug-iphonesimulator/Yield.app > "$OUT/install.txt" 2>&1; then
      seed; START="$(mktemp)"; newer=""
      while IFS='|' read -r name what <&3; do
        [ -n "$what" ] || continue
        [ "$(git ls-remote origin "refs/heads/${GITHUB_REF_NAME:-main}" | cut -f1)" = "$(git rev-parse HEAD)" ] || { note "there's something newer"; newer=1; break; }
        PATIENCE=150; [ "$AS" = -pics ] || [ "$AS" = -pics2 ] && PATIENCE=280
        if [[ "$name" = touch* ]]; then touch_it "$name" $what 2>&1 | tee -a "$OUT/says.txt"; elif [[ "$name" = behind* ]]; then behind "$name" "$what" 2>&1 | tee -a "$OUT/says.txt"; else run "$name" "$what" "$PATIENCE" 2>&1 | tee -a "$OUT/says.txt"; fi
        crashes "$START" >> "$OUT/says.txt" 2>&1; START="$(mktemp)"
        send
        # (Two that take pictures start at different places, so that together they're through sooner. The last two belong together.)
      done 3< <(if [ "$AS" = -pics ] || [ "$AS" = -pics2 ]; then sed '$d' "scripts/show$AS.txt" | sed '$d' | sort -R; tail -2 "scripts/show$AS.txt"; else cat "scripts/show$AS.txt"; fi)
      # And what it looks like among the other apps.
      [ -n "$newer" ] || { xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1; sleep 2; }; [ -n "$newer" ] || xcrun simctl io "$UDID" screenshot "$OUT/icon.png" >/dev/null 2>&1
      note "all shown"
    else note "it can't be installed"; fi
  else note "not built"; grep -E "error:|fatal" build-sim.log | sort -u | head -60 >> "$OUT/says.txt"; tail -25 build-sim.log > "$OUT/build.txt"; fi
  send
  while [ "$(git ls-remote origin "refs/heads/${GITHUB_REF_NAME:-main}" | cut -f1)" = "$(git rev-parse HEAD)" ]; do [ $SECONDS -ge $END ] && exit 0; sleep 3; done
  git pull -q origin "${GITHUB_REF_NAME:-main}"; grep -q "^stop" "scripts/show$AS.txt" && exit 0
  exec bash scripts/bench.sh $(((END - SECONDS) / 60)) "${AS#-}" # (this may be new too)
done
