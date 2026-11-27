#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?Usage: scripts/build.sh OUTPUT.app [native|universal]}
mode=${2:-native}
if [[ -e "$out" ]]; then echo "Output already exists: $out" >&2; exit 1; fi
case "$mode" in
    native) arches=("$(uname -m)") ;;
    universal) arches=(arm64 x86_64) ;;
    *) echo "Expected native or universal" >&2; exit 1 ;;
esac
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
bundle="$scratch/Codex Meter.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/"
cp Assets/AppIcon.icns "$bundle/Contents/Resources/"
slices=()
for arch in "${arches[@]}"; do
    xcrun swiftc -swift-version 5 -O -target "$arch-apple-macos13.0" \
        StatusImage.swift QuotaReader.swift main.swift -o "$scratch/$arch"
    slices+=("$scratch/$arch")
done
binary="$bundle/Contents/MacOS/CodexMeter"
xcrun lipo -create "${slices[@]}" -output "$binary"
codesign --force --sign - --identifier com.ensomniac.codex-meter "$bundle"
codesign --verify --strict "$bundle"
mkdir -p "$(dirname "$out")"
mv "$bundle" "$out"
