#!/bin/bash
set -euo pipefail

# Purpose: Ensure Xcode is usable, an iOS Simulator runtime is installed,
#          and at least one iOS device exists (create one if not).

function require_tools() {
  if ! command -v xcrun >/dev/null 2>&1; then
    echo "Error: Xcode command line tools not found. Run: xcode-select --install"
    exit 1
  fi
  if ! xcode-select -p >/dev/null 2>&1; then
    echo "Error: Xcode not selected. Install/launch Xcode from the App Store, then:"
    echo "  sudo xcode-select -s /Applications/Xcode.app"
    exit 1
  fi
}

function ensure_ios_runtime() {
  if xcrun simctl runtime list | grep -qE 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-'; then
    return 0
  fi

  echo "No iOS Simulator runtimes found. Attempting to download the latest iOS runtime…"
  sudo xcodebuild -license accept || true
  sudo xcodebuild -runFirstLaunch || true

  if ! xcodebuild -downloadPlatform iOS; then
    echo "Automatic download failed."
    echo "Manual alternative:"
    echo "  1) Download an 'iOS xx Simulator Runtime.dmg' from Apple Developer downloads."
    echo "  2) Install with: xcrun simctl runtime add /path/to/iOS_xx_Simulator_Runtime.dmg"
    exit 1
  fi
}

function ensure_at_least_one_device() {
  # Any available iOS device already?
  if xcrun simctl list devices available | grep -qE 'iPhone|iPad'; then
    return 0
  fi

  echo "No iOS Simulator devices found. Creating a default device…"

  # Find latest available iOS runtime identifier
  local runtime_id
  if command -v jq >/dev/null 2>&1; then
    runtime_id="$(xcrun simctl list runtimes -j \
      | jq -r '.runtimes
               | map(select(.name | startswith("iOS")))
               | map(select(.isAvailable))
               | sort_by(.version)
               | last.identifier')"
  else
    runtime_id="$(xcrun simctl list runtimes \
      | awk '/iOS/ && /com\.apple\.CoreSimulator\.SimRuntime\./ {id=$NF} END{print id}')"
  fi

  if [[ -z "${runtime_id:-}" ]]; then
    echo "Error: Could not determine an iOS runtime ID. Did the runtime install finish?"
    exit 1
  fi

  # Pick a common device type that usually exists
  local dtype="iPhone 15"
  if ! xcrun simctl list devicetypes | grep -q "$dtype"; then
    dtype="iPhone 14"
  fi
  if ! xcrun simctl list devicetypes | grep -q "$dtype"; then
    # Fallback to any iPhone device type
    dtype="$(xcrun simctl list devicetypes | awk -F'[()]' '/iPhone/ {print $1}' | sed 's/^[[:space:]]*//;q')"
  fi

  if [[ -z "${dtype:-}" ]]; then
    echo "Error: Could not find any iPhone device type."
    exit 1
  fi

  xcrun simctl create "Auto iPhone" "$dtype" "$runtime_id" >/dev/null
  echo "Created device: 'Auto iPhone' ($dtype) on $runtime_id"
}

# --- main ---
require_tools
ensure_ios_runtime
ensure_at_least_one_device

echo "✅ iOS Simulator setup complete."
