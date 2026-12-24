<img src="Packaging/Glen.png" width="112" alt="">

# Glen

Glen puts brightness, contrast, and webcam controls for the Dell™ U3224KB in your Mac’s menu bar. It works locally without Dell software and never opens a video or audio stream.

<img src="Docs/Menu.png" width="290" alt="Glen’s dropdown with brightness at 84%, Thunderbolt selected, and submenus for display and webcam settings.">

## Build and test

Build Glen from source on a Mac with Apple silicon and macOS 15 or later. Install Xcode with the macOS 15 SDK or newer in `/Applications`. You don’t need a paid Apple developer account.

```sh
git clone https://github.com/alechenninger/glen.git
cd glen
./Packaging/build.sh
open Glen.app
```

The build creates `Glen.app` in the project folder. You can move it to Applications.

You can run the tests from the same folder, even without the monitor connected.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift test --scratch-path .build/xcode
```

## Using Glen

Connect one U3224KB over Thunderbolt and enable **Others → DDC/CI** in the monitor’s on-screen menu. Click the sunrise icon in your Mac’s menu bar.

- Drag **Brightness** to adjust the backlight. **Input Source** shows the active connection.
- Open **Picture & Display** to change contrast or check resolution, refresh rate, and HDR status.
- Open **Webcam** to adjust zoom, focus, white balance, and anti-flicker. Turn off autofocus or automatic white balance to reveal the manual controls. Changes apply across apps. Reopen the submenu to see changes made in other apps.
- Turn on **Webcam → Disable Wake on Approach** to keep the display dark when you walk back into the room. You can still use the webcam and wake the display with the keyboard or mouse.

If you see **Display inactive**, check that the monitor is awake and part of your Mac’s desktop. The webcam works independently.

### Disable Wake on Approach

Leave **Webcam & Presence Sensor** enabled in the Dell’s menu. While Glen runs, it can block all events from the presence sensor, including any that other apps use to lock the Mac when you leave. It doesn’t change the monitor’s firmware settings.

macOS may ask for [Input Monitoring](https://support.apple.com/guide/mac-help/mchl4cedafb6/mac) because the sensor also identifies itself as a mouse. This permission is broad. Glen uses it to open just the Dell presence sensor exclusively, without reading input events. If you choose to allow it, enable **Glen** under **System Settings → Privacy & Security → Input Monitoring**. Reopen Glen if prompted, or choose **Webcam → Retry Sensor**. The submenu shows when blocking is active. You can use the other controls without this permission.

The switch starts off. Glen remembers your choice on each Mac and resumes blocking when the sensor reconnects over USB. Turn the switch off or quit Glen to release the sensor. This was tested with the display asleep and the Mac awake. Full system sleep may behave differently.

## More information

- [Troubleshoot webcam interruptions](Docs/WebcamTroubleshooting.md)
- [Native brightness slider experiment](Docs/NativeBrightness.md)
- [Design notes and hardware checks](DESIGN.md)

## License

Glen is available under the [MIT License](LICENSE).

Glen is an independent project unaffiliated with Dell Inc. Dell does not sponsor or endorse Glen. Dell is a trademark of Dell Inc. or its subsidiaries.
