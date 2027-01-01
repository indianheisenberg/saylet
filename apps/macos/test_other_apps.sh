#!/bin/bash
# Checks that Saylet notices other dictation apps come and go, also those that live in the menu bar only. Uses empty
# apps with their names. usage: test_other_apps.sh <Saylet.app>
set -euo pipefail
saylet=$1/Contents/MacOS/Saylet; t=$(mktemp -d); trap 'pkill -f "$t" || true; rm -rf "$t"' EXIT
printf 'import AppKit\nNSApplication.shared.run()\n' > "$t/main.swift"; swiftc "$t/main.swift" -o "$t/app"
make() { # name, menu bar only
  c="$t/$1.app/Contents"; mkdir -p "$c/MacOS"; cp "$t/app" "$c/MacOS/app"
  printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>test.saylet.%s</string><key>CFBundleName</key><string>%s</string><key>CFBundleExecutable</key><string>app</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><%s/></dict></plist>' "${1// /}" "$1" "$2" > "$c/Info.plist"
}
make FreeFlow true; make "Wispr Flow" false
"$saylet" --other-apps > "$t/out" & watcher=$!
sleep 3; open -g "$t/FreeFlow.app"; sleep 3; open -g "$t/Wispr Flow.app"; sleep 3
pkill -f "$t/FreeFlow.app"; sleep 3; pkill -f "$t/Wispr Flow.app"; wait $watcher
cat "$t/out"
diff "$t/out" - <<'S'
running: FreeFlow
running: FreeFlow, Wispr Flow
running: Wispr Flow
running: 
S
echo "Other apps are noticed"
