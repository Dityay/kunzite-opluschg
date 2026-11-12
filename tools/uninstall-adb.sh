#!/bin/bash
# Undo tools/install-adb.sh: drop the bind mount and restart the stock HAL.
set -eu

ADB="${ADB:-adb}"
SERVICE="oplus_charger_hal_service"
TARGET="/odm/bin/hw/vendor.oplus.hardware.charger-V10-service"
REMOTE="/data/local/tmp/opluschg"

if ! "$ADB" get-state >/dev/null 2>&1; then
    echo "error: no adb device connected" >&2
    exit 1
fi

"$ADB" shell "su -c '
stop $SERVICE 2>/dev/null || true
umount $TARGET 2>/dev/null || true
rm -f $REMOTE/service
start $SERVICE
sleep 1
service check vendor.oplus.hardware.charger.ICharger/default
'"

echo "==> Stock HAL restored"
