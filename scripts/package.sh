#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-"$PWD/dist"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/disk"
./scripts/build.sh "$work/disk/Codex Meter.app" universal
ln -s /Applications "$work/disk/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname 'Codex Meter' -srcfolder "$work/disk" "$work/Codex-Meter.dmg"
hdiutil verify "$work/Codex-Meter.dmg" >/dev/null
mv "$work/Codex-Meter.dmg" "$out/"
(cd "$out" && shasum -a 256 Codex-Meter.dmg > SHA256SUMS)
