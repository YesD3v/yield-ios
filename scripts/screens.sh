#!/bin/bash
# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# Runs Yield on an iPhone simulator and takes pictures of its screens:  screens.sh <Yield.app> <folder for the pictures> ["tab:library;wait:1;shot:library" ...]
# Without anything to try, it's what scripts/show.txt says. What can be asked is in App/State/Trying.swift.
set -uo pipefail
APP="$1"; mkdir -p "$2"; OUT="$(cd "$2" && pwd)"; . "$(dirname "$0")/phone.sh"
UDID=$(pick); [ -n "$UDID" ] || { echo "no iPhone simulator"; exit 1; }
boot; put "$APP" || exit 1; seed; START="$(mktemp)"
if [ "${3:-}" = carry ] || [ "${3:-}" = sync ]; then . "$HERE/$3.sh"; elif [ "${3:-}" = phones ]; then ONLY=1; . "$HERE/sync.sh"; elif [ -n "${3:-}" ]; then n=0; for one in "${@:3}"; do n=$((n + 1)); run "try$n" "$one"; done; else while IFS='|' read -r name what <&3; do [ -n "$what" ] && run "$name" "$what"; done 3< "$HERE/show.txt"; fi
crashes "$START"; ls "$OUT"
