# Native brightness slider experiment

[Glen’s menu bar slider](../README.md) adjusts the monitor’s backlight directly over DDC/CI. This separate experiment explores whether Control Center and System Settings can control the same backlight. You can use Glen without running it.

**The native controls and recovery process are unverified on hardware.** On the test Mac, macOS declined to create the virtual device and the test stopped before changing the display identity. Pairing, the system slider, the keyboard brightness keys, and removal of a live override still need testing.

## Before you start

**Expect a brief black screen and possible window movement.** The experiment temporarily changes how macOS identifies the display. macOS can select a different display mode or color profile. Glen checks both before attempting a brightness change. It never writes firmware to the monitor.

- Quit the menu bar app. Connect the U3224KB over Thunderbolt and use it as the only online display, awake at 6144 × 3456, 60 Hz, with HDR off. Set brightness above zero.
- Enable [HID Virtual Device](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) on an explicit macOS App ID. Check [Capability Requests](https://developer.apple.com/help/account/reference/provisioning-with-managed-capabilities/) in the Apple Developer portal. Accessibility permission alone is insufficient.
- Use a matching signing identity and provisioning profile with the `com.apple.developer.hid.virtual.device` entitlement.

## Run the one-point test

From the project folder, build with your profile path and certificate name. This replaces the local `Glen.app` with the signed build.

```sh
PROFILE="/path/to/Glen.provisionprofile" \
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" \
./Packaging/build.sh
```

Run the test without touching the brightness controls.

```sh
Glen.app/Contents/MacOS/Glen --test-native
```

The test requests a one-point decrease through macOS, reads the monitor to confirm the change, then restores the original brightness directly. Check that the two restored readings match the starting level and that Glen verifies the original mode, HDR state, and color profile.

A separate process attempts to remove the temporary identity on exit or crash. For the one-point test, it also starts cleanup after 25 seconds if the test stops responding. If the picture doesn’t return after cleanup, disconnect and reconnect the Thunderbolt cable. Check the display settings in macOS and the brightness on the monitor.

## Run the bridge

**Only run the bridge after the one-point test passes.**

```sh
Glen.app/Contents/MacOS/Glen --bridge
```

Leave the command running while you use the system slider. The bridge checks the display configuration and brightness every two seconds. It exits if the configuration changes. Press **Control-C** to stop it. Cleanup removes the temporary identity and leaves your selected brightness in place.

## How it works

The bridge follows the approach described by [Candela](https://livoni.software/candela/). It uses [CoreHID](https://developer.apple.com/documentation/corehid/hidvirtualdevice) to publish a virtual device that handles only monitor brightness. An undocumented [virtual EDID override](https://github.com/aarlint/vedid) lets macOS try to pair the display with a legacy Thunderbolt Display driver. The override changes the vendor, product, and checksum while preserving the serial number, timings, and color data.

The bridge ignores startup writes until macOS reports the monitor’s original brightness and Glen verifies the display mode and ICC profile. It sends changes made with the monitor’s joystick back to macOS as HID input reports.
