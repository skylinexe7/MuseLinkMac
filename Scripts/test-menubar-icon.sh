#!/bin/zsh
set -euo pipefail
ROOT="${0:A:h}/.."; cd "$ROOT"
mkdir -p .build-cache/menubar-verification
SOURCES=(MuseLinkMac/Core/*.swift MuseLinkMac/Services/*.swift MuseLinkMac/App/AppModel.swift MuseLinkMac/Views/*.swift .build-cache/menubar-verification/MenuBarVerification.swift)
COMMON=(-O -framework AppKit -framework SwiftUI -framework Security -framework ServiceManagement -framework UserNotifications -framework IOKit)
APP=.build-cache/menubar-verification/MenuBarVerification.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -target x86_64-apple-macosx13.0 "${COMMON[@]}" "${SOURCES[@]}" -o "$APP/Contents/MacOS/MuseLinkMenuBarVerification"
cp MuseLinkMac/Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.skylinexe7.MuseLinkMenuBarVerification' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleExecutable MuseLinkMenuBarVerification' "$APP/Contents/Info.plist"
ditto MuseLinkMac/Resources/MenuBarIcon "$APP/Contents/Resources/MenuBarIcon"
"$APP/Contents/MacOS/MuseLinkMenuBarVerification"
