# Troubleshoot webcam interruptions

If the U3224KB webcam briefly shows a gray, distorted, or frozen image, **check which Mac owns the Dell’s USB devices**. [Switching inputs](../README.md#switching-computers) can disconnect the webcam even when macOS still sees the display. On Mini DisplayPort, check the separate USB upstream cable.

For interruptions on a steady Thunderbolt connection, **try another Thunderbolt cable first**. The cable was the likely cause of the interruptions on the setup used to test [Glen](../README.md). The same symptoms can have other causes.

## Compare cables

1. Connect the monitor directly to your Mac. Note which port, app, and video settings you use.
2. Try a known-good Thunderbolt cable with the same port and settings. Compare calls of similar length.
3. If the problem persists, keep the replacement cable and try a different port.

If the picture stays intact but pulses brighter and darker under artificial light, try **Webcam → Anti-Flicker** instead. [Dell recommends matching the lighting frequency](https://www.dell.com/support/kbdoc/en-us/000214637/dell-u3224kb-monitor-usage-and-troubleshooting-guide) (50 or 60 Hz).

## Check what happened during a call

1. Before the call, turn on **Webcam → Watch USB Connection**. You can close the menu. Glen checks the webcam’s USB connection every two seconds and pauses automatic display and camera reads.
2. Note the time of any interruption. Before you stop the watch, choose **Webcam → Check Video Errors** and compare the times. Run the check again for a fresh snapshot.
3. Record the results before switching off the watch or quitting Glen. Each watch starts with an empty history.

You can reopen **Webcam** during a watch without querying the camera. Choose **Load Webcam Controls** or **Refresh** if you want to read its settings manually.

### Reading the results

| Reading | What it means |
| --- | --- |
| **Reconnects** | macOS assigned the webcam a new USB session. Sleep, a cable swap, or a KVM switch can also cause this. The time is approximate. |
| **USB video errors** | macOS logged a USB camera failing to respond. The count covers all USB cameras. An interruption can happen without a reconnect or a log entry. |
| **Last stream** | The most recent USB camera stream that macOS logged in the past hour. Check the timestamp because the stream may have started before the watch. |

With a watch running, Glen counts errors since the watch began, up to one hour. Without a watch, it checks the last ten minutes. You can quit Glen for a call and reopen it immediately afterward to check recent errors.

## Other checks

- **Video format.** If you lower the [send resolution in Google Meet](https://support.google.com/meet/answer/9302964?co=GENIE.Platform%3DDesktop&hl=en), compare **Last stream** before and after. A lower send resolution can leave the USB camera streaming at the same resolution.
- **Firmware.** For black or frozen frames, check the firmware version in the monitor’s on-screen menu. Dell’s [M2T104 release notes](https://www.dell.com/support/home/en-hk/drivers/driversdetails?driverid=k80md) mention an intermittent video issue. Glen shows a raw firmware code, which doesn’t identify the full release name. Glen never updates firmware.
