#!/bin/sh
# Builds and installs straight into /Applications (menu bar managers like Dimble need it there).
set -e
cd "$(dirname "$0")"
APP=/Applications/StandReminder.app
pkill -x StandReminder || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/"
swiftc -parse-as-library -O StandReminder.swift -o "$APP/Contents/MacOS/StandReminder"
"$APP/Contents/MacOS/StandReminder" --selftest
open "$APP"
echo "Installed and started $APP"
