#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

label=com.ensomniac.codex-meter
domain="gui/$(id -u)"
app="$HOME/Applications/Codex Meter.app"
agent="$HOME/Library/LaunchAgents/$label.plist"
mkdir -p "$HOME/Applications" "$(dirname "$agent")"
if [[ -e "$app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != "$label" ]]; then
    echo "A different app already occupies $app" >&2
    exit 1
fi

build=$(mktemp -d "$HOME/Applications/.codex-meter.XXXXXX")
trap 'rm -rf "$build"' EXIT
bundle="$build/Codex Meter.app"
./scripts/build.sh "$bundle"

job="$build/agent.plist"
plutil -create xml1 "$job"
plutil -insert Label -string "$label" "$job"
plutil -insert ProgramArguments -json '[]' "$job"
plutil -insert ProgramArguments.0 -string "$app/Contents/MacOS/CodexMeter" "$job"
plutil -insert ProgramArguments.1 -string "--managed-login" "$job"
plutil -insert AssociatedBundleIdentifiers -string "$label" "$job"
plutil -insert LimitLoadToSessionType -string Aqua "$job"
plutil -insert RunAtLoad -bool true "$job"
plutil -insert KeepAlive -json '{"SuccessfulExit":false}' "$job"
plutil -insert ThrottleInterval -integer 4 "$job"
plutil -lint "$job"

if launchctl print "$domain/$label" >/dev/null 2>&1; then
    launchctl bootout "$domain/$label"
fi
if [[ -e "$app" ]]; then mv "$app" "$build/previous.app"; fi
if ! mv "$bundle" "$app"; then
    if [[ -e "$build/previous.app" ]]; then mv "$build/previous.app" "$app"; fi
    exit 1
fi
install -m 644 "$job" "$agent"
launchctl enable "$domain/$label"
launchctl bootstrap "$domain" "$agent"
echo "Installed $app"
