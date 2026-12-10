#!/bin/bash
###############################################################################
# install_app.sh — Build & install directly to your iPhone via USB.
#
# This uses Xcode's proper code signing (free Apple ID), which means
# HealthKit and other entitlements work correctly.
#
# REQUIREMENTS:
#   - iPhone connected via USB cable
#   - Apple ID configured in Xcode (one-time setup)
#   - Developer Mode enabled on iPhone
#
# NOTE: The app expires every 7 days with a free Apple ID.
#       Just re-run this script to refresh it.
#
# USAGE:
#   ./install_app.sh
###############################################################################
set -euo pipefail

export PATH="$HOME/development/flutter/bin:$HOME/flutter/bin:/opt/homebrew/bin:/usr/local/bin:$HOME/.pub-cache/bin:$PATH"
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8

red()   { printf '\033[1;31m%s\033[0m\n' "$*"; }
green() { printf '\033[1;32m%s\033[0m\n' "$*"; }
cyan()  { printf '\033[1;36m%s\033[0m\n' "$*"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if ! command -v flutter >/dev/null 2>&1; then
  red "ERROR: 'flutter' command not found in PATH."
  red "Searched PATH: $PATH"
  exit 1
fi

DEVICE_ID=""
DEVICE_NAME=""
LAST_FLUTTER_ERR=""

# Query Flutter for a non-simulator iOS device without letting pipefail/grep abort silently.
find_ios_device() {
  local mode="$1"
  local err_file json_out err_text py_out rc=0
  err_file=$(mktemp)

  if [[ "$mode" == "wireless" ]]; then
    json_out=$(flutter devices --device-connection wireless --device-timeout 5 --machine 2>"$err_file") || rc=$?
  else
    json_out=$(flutter devices --device-connection "$mode" --machine 2>"$err_file") || rc=$?
  fi
  err_text=$(grep -v '^Unknown architecture ' "$err_file" || true)
  rm -f "$err_file"

  if [[ -n "$err_text" ]]; then
    if [[ -n "$LAST_FLUTTER_ERR" ]]; then
      LAST_FLUTTER_ERR="${LAST_FLUTTER_ERR}"$'\n'"$err_text"
    else
      LAST_FLUTTER_ERR="$err_text"
    fi
  fi

  if [[ "$rc" -ne 0 ]]; then
    return 1
  fi

  py_out=$(python3 -c '
import json
import sys

raw = sys.stdin.read().strip()
idx = raw.find("[")
if idx == -1:
    sys.exit(0)

try:
    devices = json.loads(raw[idx:])
except Exception:
    sys.exit(0)

for d in devices:
    platform = str(d.get("targetPlatform", "")).lower()
    if platform.startswith("ios") and not d.get("emulator", False):
        device_id = d.get("id", "")
        device_name = d.get("name", "")
        if device_id:
            print(f"{device_id}\t{device_name}")
            break
' <<< "$json_out"
  ) || py_out=""

  if [[ -n "$py_out" ]]; then
    DEVICE_ID="${py_out%%$'\t'*}"
    if [[ "$py_out" == *$'\t'* ]]; then
      DEVICE_NAME="${py_out#*$'\t'}"
    fi
  fi
}

# ── Check for connected iOS device ────────────────────────────────────────
cyan "Checking for connected iPhone..."

FLUTTER_FAILED=0
USB_IOS_STATUS=$(ioreg -r -c AppleUSBHostiOSDevice 2>/dev/null || true)

if ! find_ios_device attached; then
  FLUTTER_FAILED=1
fi

if [[ -z "$DEVICE_ID" && "$FLUTTER_FAILED" -eq 0 && "$USB_IOS_STATUS" != *AppleUSBHostiOSDevice* ]]; then
  cyan "No USB iPhone detected; checking wireless devices..."
  if ! find_ios_device wireless; then
    FLUTTER_FAILED=1
  fi
fi

if [[ -z "$DEVICE_ID" ]]; then
  red "═══════════════════════════════════════════════════"
  if [[ "$FLUTTER_FAILED" -ne 0 ]]; then
    red "  ERROR: 'flutter devices' failed!"
  else
    red "  ERROR: No iPhone detected!"
  fi
  red ""
  if [[ "$USB_IOS_STATUS" == *AppleUSBHostiOSDevice* ]]; then
    red "  USB note: An iPhone IS physically attached via USB,"
    red "  but iOS/CoreDevice has not unlocked or paired it yet."
    red ""
  fi
  red "  Make sure:"
  red "    1. Your iPhone is plugged in via USB (data cable, not charge-only)"
  red "    2. Your iPhone is unlocked"
  red "    3. You tapped 'Trust' on the iPhone (and 'Allow' on macOS if prompted)"
  red "    4. Developer Mode is enabled on the iPhone"
  red "    5. If still stuck, open Xcode -> Window -> Devices and Simulators"
  if [[ -n "$LAST_FLUTTER_ERR" ]]; then
    red ""
    red "  Flutter output:"
    printf '%s\n' "$LAST_FLUTTER_ERR" >&2
  fi
  red "═══════════════════════════════════════════════════"
  exit 1
fi

if [[ -n "$DEVICE_NAME" ]]; then
  green "Found device: $DEVICE_NAME ($DEVICE_ID)"
else
  green "Found device: $DEVICE_ID"
fi

# ── Force new provisioning profile ────────────────────────────────────────
cyan "Clearing cached provisioning profiles to force a full 7-day renewal..."
rm -rf ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/* 2>/dev/null || true
rm -rf ~/Library/MobileDevice/Provisioning\ Profiles/* 2>/dev/null || true
rm -rf build/ios

# ── Build & install ───────────────────────────────────────────────────────
cyan "Building the app (this takes ~90 seconds)..."

# Build the release bundle explicitly for the target device
flutter build ios --release -d "$DEVICE_ID"

cyan "Installing the app to your iPhone via devicectl..."
cyan "Keep your phone UNLOCKED during installation."

# Use devicectl to directly push the .app bundle, avoiding flutter run's flaky wireless debugger
xcrun devicectl device install app --device "$DEVICE_ID" build/ios/iphoneos/Runner.app

green ""
green "============================================"
green "  ✅ App installed on your iPhone!"
green ""
green "  The app will work for 7 days."
green "  Re-run this script to refresh."
green "============================================"

# Automatically reclaim ~10-15 GB by wiping debug symbol caches that Xcode creates during device connection
rm -rf ~/Library/Developer/Xcode/iOS\ DeviceSupport/* 2>/dev/null || true

