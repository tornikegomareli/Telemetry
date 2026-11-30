#!/usr/bin/env bash
#
# Installs the latest Telemetry into /Applications and opens it.
#
#   curl -fsSL https://raw.githubusercontent.com/tornikegomareli/Telemetry/main/install.sh | bash

set -euo pipefail

URL="https://github.com/tornikegomareli/Telemetry/releases/latest/download/Telemetry.zip"
APP="/Applications/Telemetry.app"

[[ "$(uname -m)" == "arm64" ]] || { echo "Telemetry needs a Mac with Apple silicon." >&2; exit 1; }
[[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ]] || { echo "Telemetry needs macOS 15 or later." >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading Telemetry..."
curl -fsSL "$URL" -o "$TMP/Telemetry.zip"
ditto -x -k "$TMP/Telemetry.zip" "$TMP"

# Users who are not admins cannot write to /Applications.
SUDO=""
[[ -w /Applications ]] || SUDO="sudo"

pkill -x Telemetry 2>/dev/null || true
$SUDO rm -rf "$APP"
$SUDO ditto "$TMP/Telemetry.app" "$APP"
open "$APP"

echo "Telemetry is installed. It is in the menu bar."
