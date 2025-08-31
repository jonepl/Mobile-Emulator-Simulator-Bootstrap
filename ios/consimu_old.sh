#!/bin/bash
set -euo pipefail

# --- helpers ---------------------------------------------------------------

function ensure_ios_runtime() {
  # Returns 0 if at least one iOS runtime is available; otherwise tries to download one.
  if xcrun simctl runtime list | grep -qE 'iOS .* \(.*\)'; then
    return 0
  fi

  echo "No iOS Simulator runtimes found. Attempting to download the latest iOS runtime…"
  # Ensure Xcode is selected and initialized
  if ! xcode-select -p >/dev/null 2>&1; then
    echo "Error: Xcode not found. Install Xcode and try again."
    exit 1
  fi

  sudo xcodebuild -license accept || true
  sudo xcodebuild -runFirstLaunch || true

  if ! xcodebuild -downloadPlatform iOS; then
    echo "Automatic download failed. You can manually download a runtime DMG from Apple Developer downloads and install with:"
    echo "  xcrun simctl runtime add /path/to/iOS_XX_Simulator_Runtime.dmg"
    exit 1
  fi
}

function require_tools() {
  if ! command -v xcrun >/dev/null; then
    echo "Error: Xcode command line tools not found. Run: xcode-select --install"
    exit 1
  fi
}

function list_ios_sims() {
  # Capture both exit code and output; print helpful diagnostics if empty/bad
  local json
  if ! json="$(xcrun simctl list devices available -j 2> /tmp/simctl_err.$$)"; then
    echo "Error: 'simctl' failed:"
    cat /tmp/simctl_err.$$
    rm -f /tmp/simctl_err.$$
    return 1
  fi

  if [[ -z "$json" ]]; then
    echo "Error: 'simctl' returned no JSON. Details (stderr):"
    cat /tmp/simctl_err.$$
    rm -f /tmp/simctl_err.$$
    return 1
  fi
  rm -f /tmp/simctl_err.$$

  # Prefer jq if present; fallback to Python
  if command -v jq >/dev/null 2>&1; then
    echo "$json" | jq -r '
      .devices
      | to_entries[]                                   # entries: {key: runtime, value: [devices]}
      | select(.key | contains("iOS"))
      | . as $entry
      | ($entry.key | split(".")[-1] | gsub("-"; " ")) as $runtime  # e.g., "iOS 18.0"
      | $entry.value[]
      | select(.isAvailable == true)
      | "\(.name) • \($runtime) (\(.state))\t\(.udid)"
    '
  else
    echo "$json" | /usr/bin/python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception as e:
    print(f"Error: could not parse simctl JSON: {e}")
    raise SystemExit(1)

devices = data.get("devices", {})
for runtime, arr in devices.items():
    if "iOS" not in runtime:
        continue
    # runtime looks like "com.apple.CoreSimulator.SimRuntime.iOS-18-0"
    pretty_runtime = runtime.split(".")[-1].replace("-", " ")
    for d in arr:
        if d.get("isAvailable"):
            name  = d.get("name", "Unknown")
            udid  = d.get("udid", "")
            state = d.get("state", "")
            label = f"{name} • {pretty_runtime} ({state})"
            print(f"{label}\t{udid}")
'
  fi
}

function resolve_udid_from_arg() {
  # Accept a UDID directly, or try to match by (partial) name.
  local query="$1"
  if [[ "$query" =~ ^[0-9A-F-]{36}$ ]]; then
    SELECTED_UDID="$query"
    SELECTED_LABEL="$(xcrun simctl list devices | grep -F "$query" | sed -E 's/^[[:space:]]*([^(\[]+).*/\1/' | head -1 | sed 's/[[:space:]]*$//')"
    return
  fi

  # Try exact name, then fuzzy (first match)
  while IFS=$'\t' read -r label udid; do
    name="${label%% • *}"
    if [[ "$name" == "$query" ]]; then
      SELECTED_UDID="$udid"; SELECTED_LABEL="$label"; return
    fi
  done < <(list_ios_sims)

  while IFS=$'\t' read -r label udid; do
    name="${label%% • *}"
    if [[ "$name" =~ $query ]]; then
      SELECTED_UDID="$udid"; SELECTED_LABEL="$label"; return
    fi
  done < <(list_ios_sims)

  echo "Error: Could not find a simulator matching '$query'."
  exit 1
}

function select_simulator() {
  local lines=()
  IFS=$'\n' read -r -d '' -a lines < <(list_ios_sims && printf '\0') || true

  if ((${#lines[@]} == 0)); then
    echo "Error: No iOS simulators available. Create one in Xcode > Settings > Platforms > iOS."
    exit 1
  fi

  echo "Please select an iOS simulator to start:"
  local i=1
  for row in "${lines[@]}"; do
    echo "  $i) ${row%%$'\t'*}"
    ((i++))
  done
  echo "  c) Cancel"

  read -rp "> " choice
  if [[ "$choice" =~ ^[Cc]$ ]]; then
    echo "Operation cancelled."
    exit 0
  fi
  if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#lines[@]} )); then
    echo "Invalid selection."
    exit 1
  fi

  local selected="${lines[choice-1]}"
  SELECTED_LABEL="${selected%%$'\t'*}"
  SELECTED_UDID="${selected#*$'\t'}"
}

function boot_and_open() {
  local udid="$1"

  # Boot (idempotent). Newer Xcodes support bootstatus -b to block until ready.
  if xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1; then
    :
  else
    xcrun simctl boot "$udid" >/dev/null 2>&1 || true
    # Fallback wait loop
    echo "Waiting for simulator to boot..."
    for i in {1..60}; do
      state="$(xcrun simctl list devices "$udid" | grep -F "$udid" | grep -o "Booted" || true)"
      [[ "$state" == "Booted" ]] && break
      sleep 1
    done
  fi

  # Open Simulator focused on the device
  open -a Simulator --args -CurrentDeviceUDID "$udid"
}

# --- main ------------------------------------------------------------------

require_tools
ensure_ios_runtime

SELECTED_LABEL=""
SELECTED_UDID=""

if [[ $# -gt 0 ]]; then
  resolve_udid_from_arg "$*"
else
  select_simulator
fi

echo -e "\nStarting iOS Simulator: ${SELECTED_LABEL:-$SELECTED_UDID}\n"
boot_and_open "$SELECTED_UDID"