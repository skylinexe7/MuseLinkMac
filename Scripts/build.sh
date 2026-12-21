#!/bin/zsh
set -euo pipefail
ROOT="$(cd "${0:A:h}/.." && pwd -P)"; cd "$ROOT"
mkdir -p .build-cache
python3 Scripts/localize.py MuseLinkMac/Resources
SOURCES=(MuseLinkMac/Core/*.swift MuseLinkMac/Services/*.swift MuseLinkMac/App/*.swift MuseLinkMac/Views/*.swift)
COMMON=(-O -framework AppKit -framework SwiftUI -framework Security -framework ServiceManagement -framework UserNotifications -framework IOKit)
SWIFT_FLAGS=(-module-cache-path "$ROOT/.build-cache/module-cache-v1")
swiftc "${SWIFT_FLAGS[@]}" -target x86_64-apple-macosx13.0 "${COMMON[@]}" "${SOURCES[@]}" -o .build-cache/MuseLinkMac-intel
swiftc "${SWIFT_FLAGS[@]}" -target arm64-apple-macosx13.0 "${COMMON[@]}" "${SOURCES[@]}" -o .build-cache/MuseLinkMac-arm64
lipo -create .build-cache/MuseLinkMac-intel .build-cache/MuseLinkMac-arm64 -output .build-cache/MuseLinkMac-universal
APP=.build-cache/MuseLinkMac.app
python3 - "$APP" <<'PY_CLEAN'
import pathlib, shutil, sys
p=pathlib.Path(sys.argv[1])
if p.exists(): shutil.rmtree(p)
PY_CLEAN
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build-cache/MuseLinkMac-universal "$APP/Contents/MacOS/MuseLinkMac"
cp MuseLinkMac/Resources/Info.plist "$APP/Contents/Info.plist"
ditto MuseLinkMac/Resources/Assets.xcassets "$APP/Contents/Resources/Assets.xcassets"
cp MuseLinkMac/Resources/Localizable.xcstrings "$APP/Contents/Resources/Localizable.xcstrings"
cp MuseLinkMac/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp ForAgent.md "$APP/Contents/Resources/ForAgent.md"
mkdir -p "$APP/Contents/Helpers"
# agent-desktop is distributed separately because its upstream license and
# release archive are not part of this source tree.  If a maintainer places a
# verified copy in Vendor/agent-desktop, it is bundled at the one canonical
# path; otherwise the wizard installs to that path when the bundle is writable
# (and uses its documented per-user compatibility fallback for /Applications).
if [[ -x "Vendor/agent-desktop/agent-desktop" ]]; then
  cp -p "Vendor/agent-desktop/agent-desktop" "$APP/Contents/Helpers/agent-desktop"
  [[ -f "Vendor/agent-desktop/agent-desktop-macos-helper" ]] && cp -p "Vendor/agent-desktop/agent-desktop-macos-helper" "$APP/Contents/Helpers/agent-desktop-macos-helper"
  chmod 755 "$APP/Contents/Helpers/agent-desktop" "$APP/Contents/Helpers/agent-desktop-macos-helper" 2>/dev/null || true
fi
cp MuseLinkMac/Resources/menubar-icon.png "$APP/Contents/Resources/menubar-icon.png"
ditto MuseLinkMac/Resources/MenuBarIcon "$APP/Contents/Resources/MenuBarIcon"
ditto MuseLinkMac/Resources/WizardImages "$APP/Contents/Resources/WizardImages"
 ditto MuseLinkMac/Resources/en.lproj "$APP/Contents/Resources/en.lproj"
 ditto MuseLinkMac/Resources/zh-Hans.lproj "$APP/Contents/Resources/zh-Hans.lproj"
cp MuseLinkMac/Resources/XLogo.svg MuseLinkMac/Resources/GitHubLogo.svg "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/MacOS/MuseLinkMac"
# Deliberately leave the development bundle unsigned.  Do not use ad-hoc
# signing as a substitute for a real Developer ID identity.  A maintainer may
# sign/notarize a release outside this script when an identity is available.
/usr/bin/plutil -lint "$APP/Contents/Info.plist"
file .build-cache/MuseLinkMac-universal
lipo -info .build-cache/MuseLinkMac-universal
