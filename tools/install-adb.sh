#!/bin/bash
# Live-test the adapter on a connected, rooted device without touching /odm.
# It bind-mounts the built binary over the stock V10 service, restarts init's
# service, and leaves the original binary untouched on disk. A reboot restores
# the stock binary because the bind mount is not persistent.
#
# Usage: ./tools/install-adb.sh [path-to-binary]
#        ADB="adb -s SERIAL" ./tools/install-adb.sh
set -eu

ADB="${ADB:-adb}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${1:-$ROOT/dist/vendor.oplus.hardware.charger-V10-service}"
SERVICE="oplus_charger_hal_service"
TARGET="/odm/bin/hw/vendor.oplus.hardware.charger-V10-service"
REMOTE="/data/local/tmp/opluschg"

[ -f "$BIN" ] || {
    echo "error: $BIN not found, run ./build.sh release first" >&2
    exit 1
}

if ! "$ADB" get-state >/dev/null 2>&1; then
    echo "error: no adb device connected" >&2
    exit 1
fi

if ! "$ADB" shell 'su -c id' 2>/dev/null | grep -q 'uid=0'; then
    echo "error: root (su) is required" >&2
    exit 1
fi

echo "==> Pushing $BIN"
"$ADB" shell "mkdir -p $REMOTE"
"$ADB" push "$BIN" "$REMOTE/service" >/dev/null
"$ADB" shell "chmod 0755 $REMOTE/service"

"$ADB" shell "su -c '
set -e
mkdir -p $REMOTE
[ -f $REMOTE/original-service ] || cp -f $TARGET $REMOTE/original-service
stop $SERVICE 2>/dev/null || true
umount $TARGET 2>/dev/null || true
mount --bind $REMOTE/service $TARGET
chmod 0755 $TARGET
# init refuses to start a binary whose SELinux label has no domain transition
# from init, even in permissive mode. Restore the label the ROM expects.
restorecon -v $TARGET >/dev/null 2>&1 || true
start $SERVICE
sleep 1
service check vendor.oplus.hardware.charger.ICharger/default
'"

echo "==> Service restarted. Follow logs with:"
echo "    $ADB logcat -s OplusChargerHAL"
echo "==> Restore the stock HAL with: ./tools/uninstall-adb.sh"
