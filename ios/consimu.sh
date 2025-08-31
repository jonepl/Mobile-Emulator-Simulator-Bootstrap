#!/bin/bash
set -euo pipefail

# Purpose: List/select an iOS Simulator device and launch it.
# Note: This script does NOT install runtimes or create devices.
#       If nothing is available, it will suggest running ios-sim-setup.sh.

function require_tools() {
  if ! command -v xcrun >/dev/null 2>&1; then
    echo "Error: Xcode command line tools not found. Run: xcode-select --install"
    exit 1
  fi
}

function have_any_ios_devices() {
  xcrun simctl list devices available -j \
    | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); 
arr=[dv for rt,ds in d.get("devices",{}).items() if "iOS" in rt for dv in ds if dv.get("isAvailable")]; 
print("yes" if arr else "no")' \
    | grep -q yes
}

function list_ios_sims() {
  local json
  if ! json="$(xcrun simctl list devices available -j 2> /tmp/simctl_err.$$)"; then
    echo "Error: 'simctl' failed:"; cat /tmp/simctl_err.$$; rm -f /tmp/simctl_err.$$; return 1
  fi
  if [[ -z "$json" ]]; then
    echo "Error: 'simctl' returned no JSON. Details (stderr):"; cat /tmp/simctl_err.$$; rm -f /tmp/simctl_err.$$; return 1
  fi
  rm -f /tmp/simctl_err.$$

  if command -v jq >/dev/null 2>&1; then
    echo "$json" | jq -r '
      .devices
      | to_entries[]
      | select(.key | contains("iOS"))
      | . as $entry
      | ($entry.key | split(".")[-1] | gsub("-"; " ")) as $runtime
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
  local query="$1"
  if [[ "$query" =~ ^[0-9A-F-]{36}$ ]]; then
    SELECTED_UDID="$query"
    SELECTED_LABEL="$(xcrun simctl list devices | grep -F "$query" | sed -E 's/^[[:space:]]*([^(\[]+).*/\1/' | head -1 | sed 's/[[:space:]]*$//')"
    return
  fi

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
    echo "Error: No iOS simulators available."
    echo "Run ./ios-sim-setup.sh to install a runtime and create a device."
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
    echo "Operation cancelled."; exit 0
  fi
  if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#lines[@]} )); then
    echo "Invalid selection."; exit 1
  fi

  local selected="${lines[choice-1]}"
  SELECTED_LABEL="${selected%%$'\t'*}"
  SELECTED_UDID="${selected#*$'\t'}"
}

function boot_and_open() {
  local udid="$1"
  if xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1; then
    :
  else
    xcrun simctl boot "$udid" >/dev/null 2>&1 || true
    echo "Waiting for simulator to boot..."
    for i in {1..60}; do
      state="$(xcrun simctl list devices "$udid" | grep -F "$udid" | grep -o "Booted" || true)"
      [[ "$state" == "Booted" ]] && break
      sleep 1
    done
  fi
  open -a Simulator --args -CurrentDeviceUDID "$udid"
}

# --- main ---
require_tools

# Quick pre-flight: do we have any iOS devices at all?
if ! have_any_ios_devices; then
  echo "No available iOS simulators detected."
  echo "Run ./ios-sim-setup.sh first (to install a runtime and create a device)."
  exit 1
fi

SELECTED_LABEL=""
SELECTED_UDID=""

if [[ $# -gt 0 ]]; then
  resolve_udid_from_arg "$*"
else
  select_simulator
fi

echo -e "\nStarting iOS Simulator: ${SELECTED_LABEL:-$SELECTED_UDID}\n"
boot_and_open "$SELECTED_UDID"
