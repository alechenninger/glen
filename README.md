<img src="Packaging/Glen.png" width="112" alt="">

# Glen

Control the brightness, contrast and built-in webcam of a Dell™ U3224KB monitor from the macOS menu bar. Glen talks directly to the monitor over DDC/CI and to the webcam over USB. It runs locally on Apple silicon without vendor software or a paid developer membership.

Glen is an independent project unaffiliated with Dell Inc. Dell does not sponsor or endorse Glen. Dell is a trademark of Dell Inc. or its subsidiaries.

## Using the panel

Open `Glen.app` and click the sunrise display icon in the menu bar.

<img src="Docs/Menu.png" width="290" alt="Glen’s dropdown with brightness at 84%, Thunderbolt selected, and submenus for display and webcam settings.">

Move the pointer over **Picture & Display** or **Webcam** to open a side menu. Move back into the main menu to switch controls. The arrow keys also navigate the menus, and Escape dismisses them. Keep DDC/CI enabled in the monitor’s **Others** menu. This build targets one U3224KB over Thunderbolt.

- **Brightness** adjusts the backlight. **Picture & Display** includes hardware contrast, resolution, scaling, refresh rate, HDR status and the raw firmware code. Each visible display slider checks its hardware level every two seconds. Changes are read back after writing.
- **Input Source** shows the active video input. Thunderbolt has been identified on this setup. Unverified inputs show **Unknown** with the full code in the tooltip. Video switching and USB KVM switching are deferred.
- **Webcam** reads zoom, autofocus, automatic white balance and anti-flicker once when the submenu opens. Reopen it to pick up changes from other apps. Turning off an automatic mode reveals its manual control if available. Settings affect the camera across apps. A failed read offers **Try Again**.
- **Refresh Display** (⌘R), **Displays Settings…** (⌘,) and **Quit Glen** (⌘Q) are available directly in the main menu. Refresh Display leaves webcam settings alone. Glen does not change display identification, gamma, HDR, or color profiles during normal use.

**Display inactive** appears when macOS has no single awake, active U3224KB. This can happen during high-performance Screen Sharing even with the Thunderbolt cable attached. The menu hides brightness and input, disables **Picture & Display** and stops sending display commands. **Webcam** stays available. Controls refresh from hardware when the monitor returns to the desktop and the menu is open, unless the USB watch is pausing automatic reads. A second virtual screen can coexist with an active U3224KB.

The app has no login item, network service or camera preview. It never opens a video or audio stream.

## Investigating a webcam blink

1. Before the call, turn on **Webcam → Watch USB Connection**. The watch samples the Mac’s USB registry every two seconds and pauses automatic display and webcam reads. You can reopen the submenu to check diagnostics without querying the camera. **Load Webcam Controls** or **Refresh** requests a manual read during the watch. The watch runs with the menu closed and keeps its history in memory.
2. After a glitch choose **Webcam → Check Video Errors** before turning off the watch. Repeat to update the snapshot. This reads the Mac’s local USB video log since the watch began, up to one hour. Without a watch it checks the last ten minutes. You can even quit Glen for a test and reopen it afterward.
3. Compare the last error and reconnect times with the glitch. A reconnect means macOS assigned the webcam a new USB registry ID. Sleep, cable changes and switching the KVM can do that too. A video error means macOS logged a USB video device failing to respond. It can happen without a reconnect. The count spans all USB cameras and may miss unlogged events. One error need not correspond to one visible glitch.
4. The last stream format shows the most recent USB camera start in the last hour, which can predate the watch. Compare it with the call time. To stop the watch, switch it off or quit the app. The next watch starts with an empty history.

To compare video formats, try [720p send resolution in Google Meet](https://support.google.com/meet/answer/9302964?co=GENIE.Platform%3DDesktop&hl=en) and check the logged format. If it stays at 1920 × 1080, the lower send resolution has not demonstrated a lighter USB workload. Compare a different direct Thunderbolt cable or Mac port separately.

For visible brightness pulsation under artificial light, [Dell recommends matching Anti-Flicker to the lighting frequency](https://www.dell.com/support/kbdoc/en-us/000214637/dell-u3224kb-monitor-usage-and-troubleshooting-guide). This webcam already reported 60 Hz. For a black or frozen frame, Dell’s [M2T104 release notes](https://www.dell.com/support/home/en-hk/drivers/driversdetails?driverid=k80md) mention an intermittent video issue. The monitor’s raw DDC firmware code `0x4107` does not establish its full Dell release name. Check the version in the monitor’s on-screen menu before comparing firmware releases. The app does not update firmware.

## What has been tested

On the connected U3224KB, both brightness (70 → 69 → 70%) and contrast (100 → 99 → 100%) were adjusted and restored. Two more hardware reads verified each restoration. Resolution, scaling, refresh rate, HDR state and the active ICC profile were identical before and after. The brightness test used a direct DDC write to exercise the joystick observation path.

All six webcam settings were read over USB. The panel’s camera code changed zoom from 1.00× to 1.01× and back. Two hardware reads confirmed each level. Autofocus, auto white balance and anti-flicker retained their original values. Only zoom writes were verified on the physical webcam. The diagnostics were checked against recorded events without opening a new video stream.

macOS 27.2.1 declined creation of the virtual device for the local build. The native test exited before changing the display identity. Pairing, the system slider, the keyboard brightness keys and the live EDID rollback remain unverified. [Design notes](DESIGN.md) describe the hardware investigation and possible follow-up work.

## Build and test

Use Xcode with a macOS 15 or newer SDK. This package has no third-party dependencies. The Swift Testing suite uses AppKit and runs without a U3224KB connected. Use the packaged app to check the system menu appearance. The packaging script passes the installed SDK version to the linker separately from the macOS 15 deployment target.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift test --scratch-path .build/xcode
./Packaging/build.sh
open Glen.app
```

To check positioning, open the menu, move between both submenus, dismiss the menu with a submenu open, then reopen it. The main menu should remain directly under its icon while readings load and when the webcam shows more controls.

Quit the menu app before running hardware tests. Display diagnostics target a single awake U3224KB. Display write tests require the tested 6K SDR mode at 60 Hz. Webcam diagnostics run independently.

| Command following `Glen.app/Contents/MacOS/Glen` | Behavior |
| --- | --- |
| `--status` | Report an inactive display without hardware queries. With the U3224KB as the sole active and online screen, read brightness, contrast, video input, firmware code, display mode, ICC fingerprint and native capability flags. |
| `--camera-status` | Read webcam settings, allowed ranges and USB link speed. |
| `--video-errors` | Show local USB video nonresponse times and the last logged stream format for the past hour. This can run alongside the menu app without contacting the camera. |
| `--test-contrast` | Lower contrast by one point, restore it with the rollback process and verify both contrast and brightness. |
| `--test-ddc` | Temporarily dim by one point, restore, and verify both directions of the report path without changing the display identity. |
| `--test-native` | Run the guarded native-slider experiment described below. |
| `--bridge` | Run the experimental native bridge in the foreground until Control-C or a display change. It removes the temporary identity on exit and leaves user-selected brightness in place. |

## Native slider experiment

The app uses [CoreHID](https://developer.apple.com/documentation/corehid/hidvirtualdevice) to publish a monitor-only device. It needs [HID Virtual Device](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) on an explicit macOS App ID and a matching signing identity and provisioning profile. Check the App ID's [Capability Requests](https://developer.apple.com/help/account/reference/provisioning-with-managed-capabilities/) in the Apple Developer portal. The entitlement key is `com.apple.developer.hid.virtual.device`. An Accessibility grant alone is insufficient.

With a matching profile, quit the menu app and build locally using the certificate name and profile path on your Mac.

```sh
PROFILE="/path/to/Glen.provisionprofile" \
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" \
./Packaging/build.sh
Glen.app/Contents/MacOS/Glen --test-native
```

**Expect a brief black screen and possible window movement.** The test uses an undocumented, runtime [virtual EDID override](https://github.com/aarlint/vedid) to associate the monitor with a legacy brightness device. It keeps the timing and color bytes intact. macOS can still select a different mode or profile for the temporary identity, so the test checks for an exact match before attempting a brightness change. It never flashes the monitor.

A separate process monitors the test through a pipe. It attempts cleanup on exit, crash or timeout. The one-point test has a 25-second guard deadline. If the picture fails to return after cleanup, disconnect and reconnect the Thunderbolt cable. Check Displays settings and the monitor's brightness. Only try `--bridge` after the native test passes. The persistent session checks for hardware changes every two seconds and exits on a configuration mismatch.

## License

Glen is available under the [MIT License](LICENSE).
