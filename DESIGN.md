# Glen design notes

[Glen](README.md) controls the U3224KB backlight, contrast and video input over DDC/CI. The monitor handles USB routing. The menu and the [native brightness slider experiment](Docs/NativeBrightness.md) share the logic for combining rapid brightness changes. Only the experiment changes how macOS identifies the display.

## Panel design

AppKit attaches an [NSMenu](https://developer.apple.com/documentation/appkit/nsstatusitem/menu) to the display status item. System menu rows provide highlighting, keyboard navigation and side menus. SwiftUI supplies the monitor header, sliders, readouts and webcam controls through [custom menu item views](https://developer.apple.com/documentation/appkit/nsmenuitem/view). The menu bar app has no Dock icon.

The menu bar uses a monochrome sunrise symbol. The menu itself opens with two lines of text for Glen and the display details. Finder gets a simplified sunrise at 16 and 32 points and the full monitor at larger icon sizes. Both images fill the square so macOS can round the corners. The README keeps its own rounded artwork.

The 0.2 panel expanded in place. Collapsing a section could leave its top edge below the menu bar. The main menu now reserves a stable area for brightness and the active input even while the monitor is responding. Input selection, picture details and webcam controls have independent submenus. Only the webcam item changes height as manual controls and diagnostics appear. AppKit positions all menus.

Glen checks brightness and video input every two seconds while the main menu is open and contrast while the picture submenu is open. Closing the menu stops polling and allows a pending user edit to finish. An explicitly enabled [USB watch](Docs/WebcamTroubleshooting.md) belongs to the app and continues until disabled or the app quits. Starting a watch cancels the polling task and suppresses automatic display reads on subsequent menu opens. Explicit display refreshes and edits remain available.

### Screen Sharing and display sleep

During a virtual-only Screen Sharing session, the monitor remained on Thunderbolt at 40 Gb/s and its external display service was still present. Core Graphics listed only the virtual desktop. The menu and input commands check for exactly one active, awake U3224KB among the online displays, then match its product and serial to the hardware EDID. A virtual main screen or a built-in display can coexist with an active U3224KB. The native brightness experiment requires a single display on Thunderbolt.

Opening the menu, changing screen configuration and polling all recheck this selection. A change retires the old sliders, discards pending edits and clears readings. The display actor also checks the active screen before sending each DDC packet. Returning to the physical desktop starts with a fresh hardware read. Closing the menu or switching desktops never restores a saved brightness value.

An earlier design study included presets, which are out of scope.

Leave audio to macOS. The selected USB audio device already exposes volume and mute for both output and input. [App Intents](https://developer.apple.com/videos/play/wwdc2025/260/) could be added independently of the native brightness experiment.

### Switching computers

The menu, global shortcut and [CLI](README.md#command-line) use one input command. Each request reads VCP `0x60` again before deciding whether to send a single absolute selection. Unknown replies and mismatches with the local EDID block writes. Selecting the current source is a no-op. The shortcut runs on key release and only switches away from the Mac on screen. A named selection can also reclaim the panel over a connection that remains active.

| Local connection | Video on screen | Observed reply |
| --- | --- | --- |
| Mini DisplayPort | Mini DisplayPort | `0x1010` |
| Mini DisplayPort | Thunderbolt | `0x1019` |
| Thunderbolt | Mini DisplayPort | `0x1910` |
| Thunderbolt | Thunderbolt | `0x1919` |

Both Macs could still read the Dell while it showed the other computer. The high byte of each observed reply identified the connection used to ask, and the low byte identified the picture. This allowed the Studio to bring the display back after the shared keyboard moved away. A Core Graphics notification alone cannot track the current input. The menu polls for changes made with the joystick and discards old slider requests when it switches. The DDC link can disappear after a write, so Glen reports the request and leaves confirmation to the next independent read.

With the [Dell USB assignment](README.md#switching-computers) in place, the same shortcut on both Macs completed round trips with the MacBook lid open and closed. The Moonlander on rear USB-A moved with the picture. The Studio also observed the webcam, audio and Ethernet detach and reattach. The Ethernet prompt blocked a switch until answered. Glen never changes network settings or sends vendor-specific USB commands.

The locked MacBook accepted the shared keyboard at login, and the shortcut worked again after unlock. In a separate sleep test, the power log showed `Sleep`, then `DarkWake` three seconds later. Full `Wake` occurred about a second after USB detached from the Studio. The MacBook was already in a background wake at the handoff, so this test doesn’t establish whether a switch can wake a Mac directly from deep sleep.

Glen passively looks for the Dell audio and webcam devices below the USB 2 and USB 3 hubs respectively. An open `IOMedia` entry under a recognized hub blocks switching. This check only covers devices visible locally. A missing identifying device or a disk mounted on the other computer can escape detection. Always eject shared drives first.

### Wake on approach

The U3224KB exposes the presence sensor and webcam as separate USB devices. With the Mac awake and the display asleep, macOS logged user activity from the presence sensor just before the display lit up. The [Disable Wake on Approach switch](README.md#disable-wake-on-approach) takes [exclusive HID access](https://developer.apple.com/documentation/iokit/1556660-anonymous/kiohidoptionstypeseizedevice) to that sensor. This prevents macOS and other apps from receiving all its events, including departures. Glen never reads those events or sends sensor commands.

Only the menu bar app restores this preference. Its HID manager watches for USB attachment and removal. Glen opens the sensor only if exactly one Dell `413C:D004` matches the observed primary usage `FF83:0080` and human presence collection `0020:0011`. macOS calls it “Dell Presence Sensor U3224KZ”. Each connection has its own registry ID. A KVM handoff releases the previous connection and a single new match resumes blocking. If the sensor is missing, ambiguous or inaccessible, the preference stays on and the submenu explains why blocking is inactive.

Turning off the switch or quitting closes the connection. Menu dismissal, display sleep, and the webcam USB watch leave it alone. Display sleep is the case tested here. USB wake from full system sleep may happen before macOS processes input.

Test the packaged app launched from Finder. The sensor advertises a mouse collection as well as human presence. On the test Mac, opening it triggered an Input Monitoring check. macOS attributed the command-line test to its terminal host and evaluated the app separately. A successful command-line test alone cannot confirm that Glen has permission.

### Webcam and USB diagnostics

The webcam panel queries USB independently of the Mac’s video connection to the monitor. The USB adapter finds exactly one device with vendor `413C` and product `C03D`. It sends non-exclusive [USB Video Class](https://www.usb.org/document-library/video-class-v15-document-set) control transfers on interface 0. The camera terminal is entity 1 and the processing unit is entity 3 on this device. The adapter never claims the video interfaces. [UVC selector definitions](https://github.com/torvalds/linux/blob/master/include/uapi/linux/usb/video.h) and the camera’s own USB descriptors identify the standard controls.

The Webcam submenu requests one snapshot on open. The main menu and display refresh leave the camera alone. Closing the submenu or starting the USB watch cancels the snapshot between control transfers. During the watch, checking diagnostics is passive and a manual refresh remains available. Turning off the watch with an empty, open submenu resumes the load.

Edits finish independently of the snapshot task. The camera reports its own range, step size and automatic-mode locks. A write checks the registry identity and control availability again, then reads back the result and dependent controls. Dragging zoom or focus commits on release. The panel never restores stale settings automatically after a reconnect.

The optional USB watch runs separately from the settings requests. It checks whether the same registry entry is still present. A changed ID counts as a reconnect even if a brief absence fell between samples. The last observed reconnect time is approximate. This can help correlate a call interruption with USB re-enumeration. No video frames, microphone samples, or call metadata are collected.

Short video interruptions can leave the registry ID unchanged. An explicit check queries the last hour of local macOS logs for UVCAssistant stream starts and UVCFamily error `0xe00002ed`. These messages are at info level on the tested Mac. The display shows a snapshot limited to the current watch or the last ten minutes when no watch is active. The most recent start time and dimensions can precede the watch. Error messages have no reliable device ID, so the report covers all USB cameras. It retains no raw logs. The log format and availability can vary by macOS release.

## What the hardware confirmed

The test machine was an Apple silicon Mac Studio running macOS 27.2.1. macOS identified the display as DELL U3224KB over Thunderbolt, running at 6144 × 3456 at 60 Hz. VCP `0xC9` reported the raw firmware code `0x4107`. The monitor reported MCCS 2.1 and returned a 408-byte DDC/CI capabilities string twice. Treat these results as specific to this connection.

| Feature | Evidence from this setup | Decision |
| --- | --- | --- |
| Brightness | VCP `0x10` reported 70/100. | Enabled after a 70 → 69 → 70 test. Two reads confirmed restoration. |
| Contrast | `0x12` read 100/100 repeatedly. | Enabled after a 100 → 99 → 100 test. Two reads confirmed restoration. |
| Video input | The monitor advertised `0x19`, `0x10`, and `0x11`. [Two connected Macs](#switching-computers) confirmed Mini DisplayPort and Thunderbolt. | Preserve both response bytes. Offer only the two verified sources. |
| Vendor-specific codes | `0xE7` read `0x4000`, `0xE8` read `0x0011`, and `0xE9` read `0x0000`. The function of these codes is unverified. | Leave these codes untouched. Use the Dell’s assigned USB upstream ports. |
| Color | `0x14` read `0x05` and `0xE2` read `0x00`. | Map codes to on-screen preset names before exposing them. |
| Audio | Monitor volume `0x62` read 19/100. Core Audio reports settable channel volumes and master mute on both USB endpoints named U3224KB/A. The DisplayPort output lacked those properties. | Prefer the active USB path. No audio changes were made. |
| Camera | macOS enumerated a UVC webcam with USB ID `413C:C03D`. | Read zoom 100–500, focus 1–1023, and white balance 2800–7500 K. Both automatic modes were on, anti-flicker was 60 Hz and the link was 5 Gb/s. Zoom was verified at 1.00× → 1.01× → 1.00×. Vendor-specific framing, field of view and HDR are deferred. |
| Presence sensor | With the packaged app blocking the sensor and Dell’s firmware wake setting enabled, the display stayed dark on approach. The power log identified the shared keyboard at display wake. All six webcam controls remained readable. | Offer a per-Mac switch, off by default. |

The [Dell guide](https://www.dell.com/support/kbdoc/en-us/000214637/dell-u3224kb-monitor-usage-and-troubleshooting-guide) lists the physical inputs. A capabilities entry alone [doesn't establish that a command works](https://www.ddcutil.com/command_capabilities/).

The brightness and contrast tests left resolution, scaling, refresh rate, HDR state, and ICC profile unchanged. The brightness test restored the level directly over DDC/CI to exercise the same path as a joystick change. The webcam tests read all six settings but verified writes only for zoom. The diagnostics used recorded events without opening a video stream.

## Hardware checks

The [automated tests](README.md#build-and-test) run without a monitor. To check the packaged app, open each submenu, dismiss the menu with a submenu open, then reopen it. The main menu should stay under its icon as readings load and the webcam controls change height.

The menu and CLI serialize DDC transactions with a per-user file lock. The read-only display checks work with a built-in screen alongside the Dell. Webcam checks work independently.

**To test wake on approach**, put the display to sleep with the Mac awake. Step away for 20–30 seconds and return without touching the keyboard or mouse. Compare the switch off and on. When the submenu reports that Glen is blocking events, the display should stay dark until you press a key. Check that the webcam is still available. Quit and reopen Glen to check the saved preference. After a KVM round trip, check that the switch returns to blocking when the Dell’s USB devices come back.

To inspect the display, run this command from the project folder.

```sh
Glen.app/Contents/MacOS/Glen --status
```

| Read-only option | What it checks |
| --- | --- |
| `--status` | Reports an inactive display without hardware queries. For an active display, reads brightness, contrast, input, firmware code, display mode, ICC fingerprint, and native brightness support. |
| `--input` | Reports the video input with both VCP bytes, the local connection and any recognized local Dell USB devices. |
| `--camera-status` | Reads webcam settings, allowed ranges, and USB link speed. |
| `--video-errors` | Reads USB video error times and the last stream format from the past hour of local logs without contacting the camera. |

**To test switching**, follow the [two-Mac setup](README.md#switching-computers), eject shared drives and keep the joystick available. Compare `--input` on each Mac with the picture and keyboard destination. Select each input by name, then test the shortcut on both Macs. Check a MacBook with the lid open and closed, and confirm how to wake and unlock it when necessary. If the screen stays on the first Mac, check for a pending Ethernet prompt before issuing another command.

For a sleep test, compare `Sleep` and `Wake` times on the receiving Mac with the handoff. A missing login prompt is inconclusive because macOS supports a [delay before requiring a password](https://support.apple.com/guide/mac-help/mchlp2270/mac). This command shows recent power events without process details.

```sh
pmset -g log | awk '$4 ~ /^(Sleep|DarkWake|Wake)$/ && $5 != "Requests" {print $1,$2,$4}' | tail -8
```

**The following brightness and contrast tests change hardware settings.** Quit the menu bar app and use the Dell as the only online display at 6144 × 3456 at 60 Hz with HDR off. Start with the setting above zero and leave the controls alone until the test finishes.

- `--test-ddc` lowers brightness by one point, restores it, and checks the return report without changing the display identity.
- `--test-contrast` lowers contrast by one point, uses the rollback process to restore it, and verifies both contrast and brightness.

The [native brightness slider experiment](Docs/NativeBrightness.md) has separate signing and recovery instructions for `--test-native` and `--bridge`.

## Keeping the controls responsive

Use one serial queue per display, off the main thread. Read brightness first when the panel opens. Show the last confirmed value immediately while refreshing it. During a drag, move the thumb locally and keep only the latest pending level. Read back the final value after release. If it differs, show the hardware value and offer a retry. Never interpret an empty reply as zero.

Invalidate the display connection on sleep or disconnection. Recheck the display identity on wake and reconnect before sending any commands. Stop polling when there is no active client. A monitor disappearing after an input switch is a reason to stop sending commands.

### Transport observations

The temporary native probe matched the external `DCPAVServiceProxy` by EDID vendor and model, using `IOAVServiceCreateWithService` and `IOAVServiceCopyEDID`. The tested display had vendor `0x10AC` and name `DELL U3224KB`. It reported product `0x42B0` over Thunderbolt and `0x42AC` over Mini DisplayPort. Glen uses only system frameworks for these operations.

| Operation | Sequence that worked here |
| --- | --- |
| Get VCP | Wait 60 ms, send the same Get request twice 60 ms apart, then wait 60 ms and read 12 bytes. Use I²C chip address `0x37` and data address `0x51`. Validate the declared frame length, checksum, reply opcode, result, and echoed feature. |
| Set brightness or contrast | Send the same absolute level twice 60 ms apart. Wait 210 ms after the second request, then use the paired Get sequence to verify. This timing worked, but the minimum delay is unknown. |
| Set video input | Choose VCP `0x60` with `0x0010` for Mini DisplayPort or `0x0019` for Thunderbolt. Send once from Mini DisplayPort. From Thunderbolt send the identical packet twice 60 ms apart. No retry or immediate readback. |
| Capabilities | Use paired requests with an advancing offset. Validate the echoed offset and checksum, and collect up to 32 payload bytes per reply. |

In a controlled comparison across brightness, contrast, input, and volume, paired Get requests returned **12 valid replies out of 12**. Single requests returned **12 empty replies out of 12**. For brightness, single writes reported transport success twice while readback stayed at 70. Paired writes with a longer wait produced the verified 70 → 69 → 70 result.

On the MacBook, single input writes from the menu and CLI both reported success without switching the picture or showing a prompt. With a pair of identical absolute packets over Thunderbolt, Glen switched the picture and USB devices back to the Studio. Both packets carry the one destination chosen at the start of the transaction. Never automatically repeat a toggle or a switch.

[BrightnessBar](https://github.com/Webdrian/BrightnessBar#technical-notes) also reports that sending a read request twice improved reliability on Apple silicon. The delays in the table worked on this U3224KB and may vary with the display and connection.

Useful [DDC/CI](https://glenwing.github.io/docs/VESA-DDCCI-1.1.pdf#page=19) test cases include the brightness Get payload `82 01 10 AC`, the 70/100 reply `6E 88 02 00 10 00 00 64 00 46 86`, and the empty response `6E 80 BE`. Exercise the real encoder and decoder with these bytes, corrupted checksums, and mismatched feature codes. Test coalescing and disconnects with a deterministic clock before hardware testing.

The main maintenance risk is the [undocumented IOKit interface](https://github.com/hiteshsuthar1410/MacOS-External-Display-Brightness-Controller/blob/main/Sources/DDCKit/IOAVService.swift). Isolate it behind a small adapter and fail gracefully if macOS changes it. Plan for local use or direct distribution given [Apple's public API requirement](https://developer.apple.com/app-store/review/guidelines/#software-requirements) for the Mac App Store.
