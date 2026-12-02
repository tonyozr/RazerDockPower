# RazerDockPower: install

Makes the Razer USB4 Dock give 1100 mA to its USB ports, so bus-powered devices
that need more than 500 mA work through the dock.

> **Use at your own risk.** No warranty. See Disclaimer at the end.

This build only works on Macs whose Provisioning UDID was registered by the person who sent it.
Find yours: Apple menu > About This Mac > More Info > System Report > Hardware > "Provisioning UDID".

## Install

1. Unzip and move **RazerDockPower.app** to **/Applications** (required: macOS installs drivers only from there).
2. Open it. macOS will refuse the first time because the app is not notarized:
   open System Settings > Privacy & Security, scroll down, click **Open Anyway**, confirm.
3. In the app click **Install driver**.
4. Approve it: System Settings > General > Login Items & Extensions > **Driver Extensions** > enable RazerDockPower.
5. **Unplug the dock from the Mac and plug it back in.** The new power limit applies only when the hub reconnects.
6. In the app click **Refresh status**: the dock hubs should show "1100 mA", and "Devices refused power" should be empty.

Check from Terminal (optional):
```
systemextensionsctl list | grep RazerDockPower      # [activated enabled]
ioreg -p IOUSB -l -w0 | grep kUSBFailedRequestedPower   # empty = every device got enough power
```

## Uninstall

Open the app and click **Remove driver** (or move the app to the Trash and confirm removing the extension).

## Troubleshooting

- "Failed: … OSSystemExtensionErrorDomain 8/9" or the driver never activates: this Mac is probably
  not in the build's profile. Send your Provisioning UDID and ask for a new build.
- Hubs show "Not found": your dock may use different hub chips. Send the output of
  `ioreg -p IOUSB -w0` so the matching can be extended.

## Disclaimer

**Use at your own risk.** Unofficial software, not affiliated with or endorsed by Razer, VIA Labs or Apple.
It only tells macOS that the dock's ports may supply 1100 mA; it does not check that the dock can
actually deliver it. Drawing too much power may cause disconnects, data loss or hardware damage.
Provided "as is", without warranty of any kind, under the MIT License (see LICENSE).
By installing it you accept full responsibility for its use. Remove it any time with **Remove driver**.
