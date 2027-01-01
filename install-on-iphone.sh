#!/bin/bash
# Builds PropsBag for a connected iPhone, installs it and opens it.
#
#   ./install-on-iphone.sh              the first connected iPhone
#   ./install-on-iphone.sh "My iPhone"  a phone picked by name
#
# Run it from your own Terminal with the phone plugged in. Signing uses the Apple account you are
# signed in to in Xcode (Xcode > Settings > Accounts). A free "Personal Team" signs an app for
# 7 days at a time, so run this again when the app stops opening.
set -euo pipefail
cd "$(dirname "$0")"

want="${1:-}"
list=$(mktemp)
trap 'rm -f "$list"' EXIT
xcrun devicectl list devices --json-output "$list" > /dev/null 2>&1 || true

# The first real, paired iPhone this Mac can reach right now, as "<device id> <hardware id> <name>".
found=$(python3 - "$list" "$want" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    devices = []
want = sys.argv[2]
for d in devices:
    hw = d.get("hardwareProperties", {})
    conn = d.get("connectionProperties", {})
    name = d.get("deviceProperties", {}).get("name", "")
    # the list also holds the Mac's Simulators ("reality": "simulated"); only a real phone counts
    if hw.get("deviceType") != "iPhone" or hw.get("reality") != "physical":
        continue
    if conn.get("pairingState") != "paired":
        continue
    if conn.get("tunnelState") == "unavailable" or (want and name != want):
        continue
    print(d.get("identifier", ""), hw.get("udid", ""), name)
    break
PY
)

if [ -z "$found" ]; then
  echo "No iPhone is connected. Plug it in, unlock it and tap Trust, then run this again."
  exit 1
fi
read -r device udid name <<< "$found"

build() {
  xcodebuild -project PropsBag.xcodeproj -scheme PropsBag -configuration Debug \
    -destination "$1" -destination-timeout 15 -derivedDataPath build \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build
}

echo "Building PropsBag for ${name}..."
# Building for the phone itself also registers a new phone with your Apple account, but Xcode
# needs the phone unlocked for that. If it fails, build for any iPhone instead, which is enough
# for a phone that is already registered.
if ! build "id=${udid}"; then
  echo "Trying again without waiting on the phone..."
  if ! build "generic/platform=iOS"; then
    echo
    echo "The build failed. If the error above says the login details were rejected, sign in"
    echo "again under Xcode > Settings > Accounts, wait a minute, then run this again."
    exit 1
  fi
fi

echo "Installing on ${name}..."
if ! xcrun devicectl device install app --device "$device" build/Build/Products/Debug-iphoneos/PropsBag.app; then
  echo
  echo "The phone refused the app. If the error above mentions the maximum number of installed"
  echo "apps, delete one of your own apps from the phone (a free Apple account allows three)."
  exit 1
fi

echo "Opening PropsBag..."
if xcrun devicectl device process launch --device "$device" Mr.Tea.PropsBoard > /dev/null 2>&1; then
  echo "Done. PropsBag is open on ${name}."
else
  echo "Installed, but the phone wouldn't open it. Unlock the phone and tap PropsBag. If it says the"
  echo "developer isn't trusted, allow it under Settings > General > VPN & Device Management."
fi
