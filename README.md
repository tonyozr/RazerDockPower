# RazerDockPower

> **Unofficial, use at your own risk.** No warranty; see [Disclaimer](#disclaimer).

A DriverKit extension that tells macOS the USB2 ports of the Razer USB4 Dock can supply 1100 mA,
so bus-powered devices that need more than 500 mA work through it (by default macOS
grants only 500 mA per port through the dock).

No driver code runs. The personalities in `Driver/Info.plist` make the kernel's built-in
`AppleUSBHostMergeProperties` merge `kUSBWakePortCurrentLimit` / `kUSBSleepPortCurrentLimit` = 1100
into the dock's VIA Labs hubs.
No kext, no Reduced Security, no SIP changes.

![RazerDockPower app window: both dock hubs at 1100 mA, no devices refused power](docs/screenshot.png)

| Dock hub | VID:PID |
|---|---|
| VIA Labs USB2.0 Hub | 2109:2822 |
| VIA Labs USB2.0 Hub | 2109:2817 |

Matching is by VID:PID only, so any hub firmware revision matches.

## Layout

- `App/`: SwiftUI host app. "Install driver" / "Remove driver", plus a hub status view read from the IORegistry.
- `Driver/`: the dext. `Info.plist` with the personalities, `Driver.entitlements`, and a placeholder class (a dext must contain an executable).
- `Config/Signing.xcconfig`: placeholders only. Real Team ID and prefix are injected at build time.
- `Makefile` + `scripts/build.swift`: build, install, share, release, status (run `make` for the list).
- `scripts/make_icon.swift`: draws the app icon into `App/Assets.xcassets` (`swift scripts/make_icon.swift`).
- `scripts/INSTALL.md`: instructions packed into the shared zip. `scripts/ExportOptions.plist`: Developer ID export.

## Make targets

| Command | What it does |
|---|---|
| `make signing` | show the Team ID and bundle prefix the build will use |
| `make build` | Debug build, development-signed (Macs registered in the team only) |
| `make install` | `build` + copy to /Applications + open the app |
| `make share` | clean build + `dist/RazerDockPower-<version>.zip` with `INSTALL.md` |
| `make release` | Developer ID archive + notarize + staple (`NOTARY_PROFILE=razer-notary` by default) |
| `make status` | driver state, hub port limits, devices refused power, `drutil list` |
| `make bump` | increment the build number so macOS replaces an installed driver |
| `make clean` | remove `build/` and `dist/` |

Signing needs no setup and no personal data is stored in the project: on each build the script
takes the Team ID of the paid team signed in to Xcode (Settings > Accounts) and derives the bundle
prefix from the team name (`com.<name>`, stable between builds). It writes them to
`build/Signing.generated.xcconfig`, which `Config/Signing.xcconfig` includes, and deletes that file
when xcodebuild finishes. Override with `make build TEAM_ID=XXXXXXXXXX BUNDLE_PREFIX=com.you`.
To build from the Xcode app, create `build/Signing.generated.xcconfig` with those two values yourself.

Each target calls `swift scripts/build.swift <command>`, which runs `xcodebuild` (DriverKit can only be built by xcodebuild).

## Local Debug build (verified, no Apple request needed)

Works on Apple Silicon with Full Security and SIP enabled (tested on macOS 27.2, Xcode 27.2):

```sh
make install   # then: Install driver → approve in System Settings → replug the dock
make status    # hubs should show 1100 mA
```

Debug signs the dext with `Driver/Driver-Debug.entitlements` (USB transport "Development Only",
`idVendor = "*"`). Xcode issues the "DriverKit Team Provisioning Profile" automatically for a paid team.
This build runs only on Macs registered in the team. The steps below are needed only for a
Developer ID build to distribute.

## Sharing with a few people (development build)

1. Ask for their **Provisioning UDID** (System Report > Hardware).
2. Add it at developer.apple.com > Certificates, Identifiers & Profiles > Devices > "+" (up to 100 Macs per year).
3. Run `make share`. It rebuilds with refreshed profiles, lists the Macs the build
   is provisioned for, and writes `dist/RazerDockPower-<version>.zip` with `INSTALL.md` for the recipient.
4. Send the zip. They follow `INSTALL.md` (move to /Applications, Open Anyway, Install driver, approve, replug the dock).

Development profiles expire after about a year; rebuild and resend then.

## Updating an installed driver

macOS replaces the driver only when its build number grows:
```sh
make bump && make install   # then click Install driver and replug the dock
```

## 1. Entitlements from Apple (Developer ID / Release only)

The driver's App ID needs these DriverKit entitlements:

- `com.apple.developer.driverkit`
- `com.apple.developer.driverkit.transport.usb` with `idVendor = 8457` (0x2109, VIA Labs)

The app also needs `com.apple.developer.system-extension.install` (System Extension capability), which you can enable yourself.

Steps:
1. developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → create two App IDs:
   `<prefix>.RazerDockPower` (capability **System Extension**) and
   `<prefix>.RazerDockPower.Driver` (capabilities **DriverKit**, **DriverKit USB Transport**).
2. If the DriverKit capabilities aren't available right away, request them at
   https://developer.apple.com/contact/request/system-extension/
   Ask for DriverKit and USB Transport for vendor ID 0x2109, and explain the purpose
   (`AppleUSBHostMergeProperties` personalities for port power, no code runs).
3. If you set up profiles by hand, create Developer ID provisioning profiles for both App IDs.

## 2. Configure

Nothing to edit: builds pick up the paid team signed in to Xcode (check with `make signing`). To set the values explicitly:
```
make release TEAM_ID=ABCDE12345 BUNDLE_PREFIX=com.yourname
```

## 3. Build and notarize

```sh
xcrun notarytool store-credentials razer-notary --apple-id <Apple ID> --team-id <TEAMID>
make release NOTARY_PROFILE=razer-notary
```
It prints the final dext's entitlements. Check that `driverkit` and `transport.usb` with 8457 are present.
If automatic signing doesn't pick up a Developer ID profile with DriverKit, select the profiles
manually in Xcode (Signing & Capabilities → uncheck Automatic) and set `signingStyle` to `manual`
in `scripts/ExportOptions.plist`.

## 4. Install

1. Copy `build/export/RazerDockPower.app` to `/Applications` (macOS installs system extensions only from there).
2. Launch it and click **Install driver**.
3. Approve the driver in System Settings → General → Login Items & Extensions → Driver Extensions
   (on older macOS: Privacy & Security).
4. Replug the dock. Click **Refresh status** in the app: the hubs should show "1100 mA", and the
   no device should appear under "Devices refused power".

Check from Terminal:
```sh
systemextensionsctl list
ioreg -p IOUSB -l -w0 | grep kUSBFailedRequestedPower   # empty = every device got the power it asked for
```

## Uninstall

Click **Remove driver** in the app, or move the app to the Trash (macOS offers to remove the extension).

## Other docks or hub chips

If a dock uses different hub chips, find the hub the device sits behind with `ioreg -p IOUSB -w0`,
read its `idVendor`/`idProduct` with `ioreg -p IOUSB -l -w0`, and add a personality to `Driver/Info.plist`.

## Disclaimer

**Use at your own risk.** This is an unofficial, community project. It is not affiliated with,
endorsed by, or supported by Razer Inc., VIA Labs, Inc. or Apple Inc. All product names and
trademarks belong to their respective owners.

The driver tells macOS that the dock's USB ports may supply 1100 mA instead of 500 mA. It does not
change the dock's hardware or firmware, and it does not verify that the dock can actually deliver
that current. Drawing more power than a port or the dock's power supply can provide may cause
devices to disconnect, data loss, or damage to the dock, the connected devices or the Mac.
The values come from public examples for other docks and were tested on a single setup only.

The software is provided "as is", without warranty of any kind (see [LICENSE](LICENSE)). You are
solely responsible for installing and using it. To undo it, click **Remove driver** in the app.

## License

MIT, see [LICENSE](LICENSE).
