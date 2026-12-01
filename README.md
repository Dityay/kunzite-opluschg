# OPlus Charger HAL Adapter for Redmi Note 15 5G (kunzite)

Rust/NDK implementation of the native `ICharger` HAL, adapted from the
[Redmi 9T ("lime") build](https://github.com/slakkystar/lime-opluschg) to the
Redmi Note 15 5G ("kunzite") running a ColorOS/OOS 17 port (the port reports
itself as model CPH2769).

It reads the standard `power_supply` nodes plus the Xiaomi-style
`qcom-battery` class exposed by the kunzite kernel and serves:

```text
vendor.oplus.hardware.charger.ICharger/default   (AIDL interface version 12)
```

This is a ROM/root integration component, not an APK.

> [!WARNING]
> This service runs as root and writes charging control nodes. Test it only on
> a recoverable device with a complete backup. Incorrect integration can break
> charging, boot, or battery reporting.

## Device layout (checked over adb)

The original project targeted `lime` (Redmi 9T). On kunzite the layout is
different. Everything below was verified on the connected device:

| Purpose | Node used |
| --- | --- |
| Battery status/capacity | `/sys/class/power_supply/battery/{status,capacity}` |
| Temperatures | `battery/uevent` + `usb/uevent` (`POWER_SUPPLY_TEMP`; the `temp` attrs are mode 000) |
| Battery pack current/voltage | `/sys/class/power_supply/battery/{current_now,voltage_now}` |
| Pack capacity / design | `battery/{charge_full,charge_full_design,charge_counter}` |
| Cycle count | `battery/cycle_count` |
| USB input | `/sys/class/power_supply/usb/{online,type,current_max,current_now,voltage_now}` |
| Wireless | `/sys/class/power_supply/wireless/online` |
| USB real type / PD / QC | `/sys/class/qcom-battery/{real_type,usb_real_type,pd_verifed,quick_charge_type}` |
| Fast-charge mode | `/sys/class/qcom-battery/fast_chg_mode` |
| Charge pump current | `/sys/class/qcom-battery/cp_bus_current` |
| Remaining capacity / SOH | `/sys/class/qcom-battery/{fg1_rm,fg1_soh,soh}` |
| UI SOH (battery health) | `/sys/class/qcom-battery/ui_soh` (first value) |
| Battery type / serial | `/sys/class/qcom-battery/{battery_type,soh_sn}` |
| Typec mode / orientation | `/sys/class/qcom-battery/{typec_mode,typec_cc_orientation}` |
| Decimal SOC | `/sys/class/qcom-battery/{soc_decimal,soc_decimal_rate}` |
| Charge limit | `/sys/class/power_supply/battery/charge_control_end_threshold` |
| Bypass charging | `/sys/class/qcom-battery/bypass_chg` (requires custom `qti_battery_charger.ko` LKM) |
| Smart/night charging, input suspend | `/sys/class/qcom-battery/{smart_chg,night_charging,input_suspend}` |
| Moisture / flash | `/sys/class/qcom-battery/{moisture_detection_status,flash_active}` |
| Reverse charge (OTG trigger) | `/sys/class/qcom-battery/reverse_quick_charge` |
| Debug overrides | `/sys/class/qcom-battery/{fake_soc,fake_soh,fake_cycle,fake_temp}` |

### Adapter-specific notes

- There is **no `ac`, `cp` or `dc` power supply** on kunzite. `ac_online` maps
  to the `usb` supply, and `cp_online` is derived from an elevated VBUS
  (>= 8 V) because no charge-pump `online` node exists.
- `battery/charge_control_limit` is a current-limit level (0-15) on this
  kernel, **not** a charge-stop percentage, so it is never written.
  Charge limiting uses `charge_control_end_threshold` (`0` = no limit,
  `1..100` = stop level).
- **Bypass charging requires the custom kernel module**: hardware bypass
  charging (`/sys/class/qcom-battery/bypass_chg`) **only works when using the
  custom [`qti_battery_charger.ko`](vendor_dlkm/lib/modules/qti_battery_charger.ko)
  LKM** included in this repository (installed to
  `/vendor_dlkm/lib/modules/qti_battery_charger.ko`). On the stock kernel
  module, the `bypass_chg` node does not exist and bypass charging will not
  work.
- `qcom-battery/soc_decimal` reports only the fractional part
  (`76` = `.76 %`), which the adapter combines with the integer capacity.
- The battery-health screen follows the UI SOH: `getUIsohValue()` reads the
  first value of `qcom-battery/ui_soh` (e.g. `99 103 0 ...` -> `99`), falling
  back to `soh_new`/`fg1_soh` when the node is unavailable.
- `power_supply/*/temp` is mode `000` on this ROM, so temperatures fall back
  to the readable `uevent` files (`POWER_SUPPLY_TEMP`).
- The stock HAL is `vendor.oplus.hardware.charger-V10-service`; the built
  binary keeps that name so it can replace the stock file directly. The
  framework on this ROM expects AIDL **V12**, so the interface version, hash
  and manifest version are set to 12.
- `dumpsys battery` reports battery current as positive while charging on this
  platform, so the adapter does not invert the sign.
- `getPsyOtgSwitch` and `setPsyOtgSwitch` persist OTG toggle state in-memory and
  trigger wired reverse charging at `/sys/class/qcom-battery/reverse_quick_charge`
  *(untested)* so Settings' verification check succeeds without flipping off.

## Compatibility

- Android API 30 through 37; this build has only been validated against
  Android 17 / ColorOS 17 on the Redmi Note 15 5G (kunzite).
- `aarch64-linux-android` / `arm64-v8a` only.
- Native link target: Android API 26.
- VINTF AIDL version: 12. Binder interface version: 12.

## Features

- Battery, USB, PD, charge-pump, and wireless charging state.
- Background cache refreshed by power-supply uevents and timed polling.
- Fast-charge classification with USB data-port protection.
- Charge limit via `charge_control_end_threshold` / `night_charging`, and hardware
  bypass charging via `/sys/class/qcom-battery/bypass_chg` (requires the bundled
  [`qti_battery_charger.ko`](vendor_dlkm/lib/modules/qti_battery_charger.ko) LKM).
- OTG toggle state persistence and wired reverse charging trigger *(untested)*.
- Compatibility stubs for unsupported ColorOS calls (including the four
  methods added in interface version 12).

## Debugging and Diagnostics

### 1. CLI Snapshot Dump (`--dump`)

Prints a snapshot of all cached charger metrics and SOH calculations directly from sysfs without registering to Binder:

```bash
adb shell /odm/bin/hw/vendor.oplus.hardware.charger-V10-service --dump
```

Outputs:
- `charger_info_json`: USB/AC online state, capacity, battery temperature, current (mA), voltage, charging speed/technology, battery type, SOH, UI SOH, fast charge type, etc.
- `soh_debug_info`: Battery health calculation breakdown and fuel gauge state.

### 2. Logcat Tracing

The service emits tracing logs via `tracing-logcat` under the tag `OplusChargerHAL`:

```bash
adb shell logcat -s OplusChargerHAL
```

Set the `RUST_LOG` environment variable (`trace`, `debug`, `info`, `warn`, `error`) before launching the binary to adjust verbosity.

### 3. Runtime Binder Inspection

Query active HAL state via Android's `service` command:

```bash
# Query OTG switch status (tx 44 = getPsyOtgSwitch)
adb shell service call vendor.oplus.hardware.charger.ICharger/default 44

# Query charger config snapshot (tx 25 = getChgConfig, flag 30 with "Update")
adb shell service call vendor.oplus.hardware.charger.ICharger/default 25 i32 30 s16 "Update" i32 0
```

## Build

Requirements: Linux, Rust stable, `aarch64-linux-android`, Android NDK, `zip`
(for the KernelSU module), and `ripgrep` for static validation.

```bash
rustup target add aarch64-linux-android
export ANDROID_NDK_HOME="$HOME/android-ndk-r27d"
./build.sh release
```

Artifacts are written to `dist/` and a ready-to-flash `/odm` layout to `odm/`.

### Quick sysfs check without installing

```bash
adb push dist/vendor.oplus.hardware.charger-V10-service /data/local/tmp/ochg
adb shell 'chmod 755 /data/local/tmp/ochg && /data/local/tmp/ochg --dump'
```

`--dump` prints the cached `charger_info` and SOH strings once and exits.

## Install

The device must be rooted (KernelSU here) and SELinux is expected to be
permissive or have matching policy, because the service runs as `root` so it
can write the charge-stop threshold.

### KernelSU/Magisk module (permanent)

```bash
./tools/make-module.sh
```

Flash `dist/opluschg-kunzite.zip`. It overlays the stock binary, init `.rc`
and VINTF manifest under `/odm`.

> [!IMPORTANT]
> To use hardware bypass charging, you must also replace
> `/vendor_dlkm/lib/modules/qti_battery_charger.ko` with the custom LKM bundled
> at [`vendor_dlkm/lib/modules/qti_battery_charger.ko`](vendor_dlkm/lib/modules/qti_battery_charger.ko).

### Live test over adb (non-destructive)

```bash
./tools/install-adb.sh     # bind-mounts the binary, restarts the service
./tools/uninstall-adb.sh   # restores the stock HAL
```

The bind mount disappears on reboot, so a reboot is always a safe fallback.

## Validation

```bash
cargo fmt --all -- --check
cargo test --all-targets
cargo clippy --all-targets -- -D warnings
./tools/validate-static.sh
```

After installation, run the device lock/wake test from a connected ADB device:

```bash
REQUIRE_CHARGING=1 MAX_WAKE_MS=1000 ./tools/validate-device.sh 10
```

## Limitations

- Charging node names, units, permissions, and control behavior vary by kernel.
- Wireless charging, charge-pump pair telemetry, dual-cell voltages and
  battery authentication are stubs because kunzite exposes no nodes for them.
- Fast-charge classification is heuristic on this device; verify with a real
  SuperVOOC/PPS charger before shipping.
- Keep the AIDL version, interface hash, manifest version, and transaction
  order in sync (the first 130 methods must stay in the same order as the
  framework's `ICharger`).

## License

Project source is licensed under Apache-2.0. See [`LICENSE`](LICENSE).
