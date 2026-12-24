<img src="Packaging/Glen.png" width="112" alt="">

# Glen

Glen puts input switching, brightness, contrast, and webcam controls for the Dell™ U3224KB in your Mac’s menu bar. It works locally without Dell software and never opens a video or audio stream.

<img src="Docs/Menu.png" width="290" alt="Glen’s menu with brightness at 75% and Mini DisplayPort selected.">

## Build and test

Build Glen from source on a Mac with Apple silicon and macOS 15 or later. Install Xcode with the macOS 15 SDK or newer in `/Applications`. You don’t need a paid Apple developer account.

```sh
git clone https://github.com/alechenninger/glen.git
cd glen
./Packaging/build.sh
open Glen.app
```

The build creates `Glen.app` in the project folder. You can move it to Applications. The default build is signed locally. If you copy it to another Mac, macOS may ask you to [review the app before opening it](https://support.apple.com/en-us/102445). On a managed Mac, follow your organization’s software policy.

You can run the tests from the same folder, even without the monitor connected.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift test --scratch-path .build/xcode
```

## Using Glen

Connect one U3224KB over Thunderbolt or Mini DisplayPort and enable **Others → DDC/CI** in the monitor’s on-screen menu. A MacBook’s built-in screen can stay open. Click the sunrise icon in your Mac’s menu bar.

- Choose **Input Source** to see which computer is on screen or [switch computers](#switching-computers).
- Drag **Brightness** to adjust the backlight.
- Open **Picture & Display** to change contrast or check resolution, refresh rate, and HDR status.
- Open **Webcam** to adjust zoom, focus, white balance, and anti-flicker. Turn off autofocus or automatic white balance to reveal the manual controls. Changes apply across apps. Reopen the submenu to see changes made in other apps.
- Turn on **Webcam → Disable Wake on Approach** to keep the display dark when you walk back into the room. You can still use the webcam and wake the display with the keyboard or mouse.

If you see **Display inactive**, check that the monitor is awake and part of your Mac’s desktop. The webcam works independently.

### Disable Wake on Approach

Leave **Webcam & Presence Sensor** enabled in the Dell’s menu. While Glen runs, it can block all events from the presence sensor, including any that other apps use to lock the Mac when you leave. It doesn’t change the monitor’s firmware settings.

macOS may ask for [Input Monitoring](https://support.apple.com/guide/mac-help/mchl4cedafb6/mac) because the sensor also identifies itself as a mouse. This permission is broad. Glen uses it to open just the Dell presence sensor exclusively, without reading input events. If you choose to allow it, enable **Glen** under **System Settings → Privacy & Security → Input Monitoring**. Reopen Glen if prompted, or choose **Webcam → Retry Sensor**. The submenu shows when blocking is active. You can use the other controls without this permission.

The switch starts off. Glen remembers your choice on each Mac and resumes blocking when the sensor reconnects over USB. Turn the switch off or quit Glen to release the sensor. This was tested with the display asleep and the Mac awake. Full system sleep may behave differently.

## Switching computers

Glen selects the video input. The Dell’s built-in KVM moves its USB devices with the picture. A Bluetooth mouse or keyboard paired directly to a Mac stays paired to that Mac.

1. Connect one Mac to **Mini DisplayPort** for video and the separate **USB-C upstream** port for data. Connect the other Mac to **Thunderbolt upstream** for both.
2. With the Dell joystick, go to **USB** and assign **mDP** to **USB-C**. Plug the shared keyboard and mouse into the monitor’s downstream USB ports. A rear USB-A port works, including with an adapter. The adjacent Thunderbolt output is for daisy-chaining displays. See [Dell’s port diagram](https://gzhls.at/blob/ldb/4/6/f/2/ae2fd1f33e8924e58c146678b2c6b3993306.pdf#page=13).
3. Under [USB → Ethernet Switch Mode](https://gzhls.at/blob/ldb/4/6/f/2/ae2fd1f33e8924e58c146678b2c6b3993306.pdf#page=78), choose **Tie to KVM** to move wired networking too, or **Switch Manually** to leave it in place. In prompt mode, answer the question on the Dell. Letting it time out can cancel the entire switch.
4. Run Glen on both Macs. Choose **Input Source → Thunderbolt** or **Mini DisplayPort**. For one shortcut in both directions, record the same combination under **Switch Computer Shortcut…** on each Mac. Try **⌃⌥⌘K** if it’s available. The shortcut is off by default and fires on key release.

<img src="Docs/Inputs.png" width="233" alt="The Input Source submenu offers Mini DisplayPort, Thunderbolt, and a configurable shortcut.">

**Eject drives attached to the Dell before switching.** Glen blocks a switch if it detects open storage on a recognized local Dell hub. It can miss devices and cannot check the other Mac. Switching also disconnects the webcam and USB audio, which can interrupt a call.

If the destination Mac stays dark, try waking it with the shared keyboard. If it’s locked, unlock it before using the shortcut to switch back. Use the Dell joystick’s **Input Source** menu to go back if necessary. For a MacBook with the lid closed, [connect power and an external keyboard and mouse](https://support.apple.com/en-us/102501) and [approve the accessories](https://support.apple.com/en-us/102282) with the lid open first.

### Command line

Run the executable inside `Glen.app`, for example `/Applications/Glen.app/Contents/MacOS/Glen --input`. The menu bar app can stay open.

| Option | Action |
| --- | --- |
| `--input` | Read the active video input, this Mac’s connection, and locally visible Dell USB devices. |
| `--input displayport` | Select Mini DisplayPort. |
| `--input thunderbolt` | Select Thunderbolt. |
| `--switch` | Switch to the other computer if this Mac is currently shown, like the shortcut. |

A named selection can bring a Mac back while its display connection is still active. “Requested” means Glen sent one command. Check the picture and any prompt on the Dell before trying again.

## More information

- [Troubleshoot webcam interruptions](Docs/WebcamTroubleshooting.md)
- [Native brightness slider experiment](Docs/NativeBrightness.md)
- [Design notes and hardware checks](DESIGN.md)

## License

Glen is available under the [MIT License](LICENSE).

Glen is an independent project unaffiliated with Dell Inc. Dell does not sponsor or endorse Glen. Dell is a trademark of Dell Inc. or its subsidiaries.
