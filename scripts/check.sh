#!/bin/bash
# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# Finds every mistake at once, without building anything. On a build computer it can stay for a few minutes: it says what it found on the
# branch "mac-says" and looks again when something new was pushed.   check.sh [minutes to stay]
END=$((SECONDS + 60 * ${1:-0}))
look() {
  { xcrun -sdk iphoneos swiftc -typecheck -parse-as-library -swift-version 5 -target arm64-apple-ios26.0 -D DEBUG -j2 -continue-building-after-errors -Xfrontend -solver-expression-time-threshold=12 $(find Core App Shared -name '*.swift') 2>&1
    xcrun -sdk iphoneos swiftc -typecheck -parse-as-library -swift-version 5 -application-extension -target arm64-apple-ios26.0 Widget/*.swift Shared/*.swift 2>&1
    xcrun -sdk iphoneos swiftc -typecheck -parse-as-library -swift-version 5 -application-extension -target arm64-apple-ios26.0 Share/*.swift 2>&1; } | sed "s#$PWD/##" > check.full
  grep -E "error:" check.full | sort -u > check.log
  grep -E "warning:" check.full | sort -u > check.warnings
  [ ! -s check.log ] && ! grep -q "fatalError\|crash" check.full
}
say() {
  [ -n "${GITHUB_TOKEN:-}" ] || return 0
  local d; d=$(mktemp -d); { echo "commit $(git rev-parse --short HEAD): $1"; cat check.log; echo "== warnings"; cat check.warnings; } > "$d/check.txt"; cp check.full "$d/"
  (cd "$d" && git init -q && git add . && git -c user.name=mac -c user.email=mac@localhost commit -qm "$1" && git push -qf "https://x-access-token:$GITHUB_TOKEN@github.com/$GITHUB_REPOSITORY" HEAD:refs/heads/mac-says)
}
while :; do
  T=$SECONDS; look; OK=$?; echo "looked for $((SECONDS - T)) s"
  if [ $OK = 0 ]; then say fine; echo "fine"; sed -n 1,40p check.warnings; exit 0; fi
  say "$(wc -l < check.log) mistakes"; head -120 check.log
  while [ "$(git ls-remote origin "refs/heads/${GITHUB_REF_NAME:-main}" | cut -f1)" = "$(git rev-parse HEAD)" ]; do [ $SECONDS -ge $END ] && exit 1; sleep 3; done
  git pull -q origin "${GITHUB_REF_NAME:-main}"
  exec bash scripts/check.sh $(((END - SECONDS) / 60)) # (this may be new too)
done
