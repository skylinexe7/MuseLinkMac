#!/bin/zsh
set -euo pipefail
ROOT="$(cd "${0:A:h}/.." && pwd -P)"; cd "$ROOT"
mkdir -p .build-cache
SWIFT_FLAGS=(-module-cache-path "$ROOT/.build-cache/module-cache-v1")
swiftc "${SWIFT_FLAGS[@]}" -typecheck -target x86_64-apple-macosx13.0 MuseLinkMac/Core/*.swift MuseLinkMac/Services/*.swift MuseLinkMac/App/*.swift MuseLinkMac/Views/*.swift
swiftc "${SWIFT_FLAGS[@]}" -target x86_64-apple-macosx13.0 MuseLinkMac/Core/Models.swift MuseLinkMac/Core/Export.swift Tests/ModelTests.swift -o .build-cache/model-tests
.build-cache/model-tests

# Menu-bar artwork is supplied as a PNG set; keep the runtime asset and all
# @2x-sized variants present so the status item remains crisp on Retina Macs.
for icon in \
  MuseLinkMac/Resources/menubar-icon.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-master.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-16.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-18.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-20.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-32.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-36.png \
  MuseLinkMac/Resources/MenuBarIcon/menubar-icon-40.png; do
  [[ -s "$icon" ]] || { echo "Missing menu-bar icon: $icon" >&2; exit 1; }
done
echo "Menu-bar icon assets present"
