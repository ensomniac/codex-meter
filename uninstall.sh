#!/bin/bash
# Remove only the per-user installation made by install.sh.
set -euo pipefail
label=com.ensomniac.codex-meter
app="$HOME/Applications/Codex Meter.app"
agent="$HOME/Library/LaunchAgents/$label.plist"
[[ -f "$agent" ]] || { echo "No source-installed LaunchAgent was found."; exit 0; }
[[ "$(plutil -extract Label raw "$agent")" == "$label" ]]
[[ "$(plutil -extract ProgramArguments.0 raw "$agent")" == "$app/Contents/MacOS/CodexMeter" ]]
if [[ -e "$app" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == "$label" ]]
fi
domain="gui/$(id -u)"
if launchctl print "$domain/$label" >/dev/null 2>&1; then launchctl bootout "$domain/$label"; fi
rm -f "$agent"
rm -rf "$app"
echo "Removed the source installation."
