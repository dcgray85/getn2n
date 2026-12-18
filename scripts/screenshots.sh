#!/bin/zsh
#
# Captures raw App Store screenshots of GetN2n from a simulator.
#
# Usage:  scripts/screenshots.sh "<simulator name>" [output folder]
#   e.g.  scripts/screenshots.sh "iPhone 17 Pro Max"
#
# First run the app once (Debug, Cmd-R) on that simulator so it's installed.
# List simulator names with:  xcrun simctl list devices available

set -e
DEVICE="${1:?Give a simulator name, e.g. \"iPhone 17 Pro Max\"}"
OUT="${2:-$HOME/Desktop/GetN2n-screenshots}/$DEVICE"
APP=com.dcgray.getn2n
mkdir -p "$OUT"

# Several simulators can share a name (one per iOS version), so by name alone
# simctl may pick a different one than Xcode ran on. Prefer the booted one.
SIM=$(xcrun simctl list devices booted | grep -F "    $DEVICE (" | head -1 \
      | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
SIM=${SIM:-$DEVICE}

xcrun simctl bootstatus "$SIM" -b >/dev/null
# The app must already be installed on this simulator.
if ! xcrun simctl get_app_container "$SIM" $APP >/dev/null 2>&1; then
    echo "GetN2n isn't installed on \"$DEVICE\"."
    echo "In Xcode, pick \"$DEVICE\" as the run destination, press Cmd-R once, then run this again."
    exit 1
fi

# Show the Simulator window if it can be found; screenshots don't need it,
# since simctl captures straight from the booted device.
open -a Simulator 2>/dev/null || true

# A clean status bar: 9:41, full signal, full battery.
xcrun simctl status_bar "$SIM" override --time 9:41 \
    --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100

# shoot <file name> <seconds to wait> <launch arguments...>
shoot() {
    local name=$1 wait=$2; shift 2
    xcrun simctl terminate "$SIM" $APP 2>/dev/null || true
    xcrun simctl launch "$SIM" $APP "$@" >/dev/null
    sleep $wait
    # JPEG has no alpha channel, which App Store Connect rejects in PNGs.
    xcrun simctl io "$SIM" screenshot --type=jpeg "$OUT/$name.jpg" >/dev/null
    echo "Saved $OUT/$name.jpg"
}

shoot 1-in-tune   5  -tuningName "Standard" -screenshot "45:0"
shoot 2-flat      9  -tuningName "Standard" -screenshot "40:0,45:0,50:-18"
shoot 3-way-off   7  -tuningName "Standard" -screenshot "40:0,45:-80"
shoot 4-all-tuned 13 -tuningName "Standard" -screenshot "40:0,45:0,50:0,55:0,59:0,64:0"
shoot 5-drop-d    5  -tuningName "Drop D"   -screenshot "38:-6"

xcrun simctl terminate "$SIM" $APP 2>/dev/null || true
xcrun simctl status_bar "$SIM" clear
echo "Done: $OUT"
