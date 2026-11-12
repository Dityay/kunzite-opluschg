#!/bin/bash
# Build a KernelSU/Magisk module that permanently overrides the stock
# vendor.oplus.hardware.charger HAL on kunzite.
#
# Usage: ./tools/make-module.sh [out.zip]
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/dist/opluschg-kunzite.zip}"
BIN="$ROOT/dist/vendor.oplus.hardware.charger-V10-service"
RC="$ROOT/vendor.oplus.hardware.charger-V10-service.rc"
MANIFEST="$ROOT/manifest_oplus_charger_aidl.xml"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

[ -f "$BIN" ] || {
    echo "error: $BIN not found, run ./build.sh release first" >&2
    exit 1
}

mkdir -p "$STAGE/odm/bin/hw" "$STAGE/odm/etc/init" "$STAGE/odm/etc/vintf/manifest"
cp "$BIN" "$STAGE/odm/bin/hw/vendor.oplus.hardware.charger-V10-service"
cp "$RC" "$STAGE/odm/etc/init/vendor.oplus.hardware.charger-V10-service.rc"
cp "$MANIFEST" "$STAGE/odm/etc/vintf/manifest/manifest_oplus_charger_aidl.xml"
chmod 0755 "$STAGE/odm/bin/hw/vendor.oplus.hardware.charger-V10-service"

cat >"$STAGE/module.prop" <<'EOF'
id=opluschg_kunzite
name=OPlus Charger HAL adapter (kunzite)
version=v12
versionCode=12
author=slakkystar (adapted)
description=Reads /sys/class/qcom-battery and serves vendor.oplus.hardware.charger.ICharger/default.
EOF

mkdir -p "$(dirname "$OUT")"
(cd "$STAGE" && zip -qr - .) >"$OUT"
echo "==> $OUT"
