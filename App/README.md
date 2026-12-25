# Sony Connect+ for macOS (Swift)

Sony Connect+ is a macOS-only rewrite of SonyBridge in Swift, with Liquid Glass throughout. It needs macOS 26 or later and
Xcode 26 or later. The cross-platform C++ client it was ported from is in the
[upstream repo](https://github.com/AmitRajput-Dev/SonyBridge).

## Layout

| Folder | What it is |
|---|---|
| `SonyKit/` | Swift package: the Sony protocol (both generations), the Bluetooth RFCOMM link, and a simulated WH-1000XM5. No UI. |
| `SonyConnectPlus/` | The app: SwiftUI window and menu-bar panel. Xcode picks up every file in this folder automatically. |
| `SonyConnectPlus.xcodeproj` | Opens the app. SonyKit is a local package dependency. |

## Run

```sh
open App/SonyConnectPlus.xcodeproj
```

Then press ⌘R. On the first connection, macOS asks for Bluetooth permission.

Quit any other copy of the app (or the old SonyBridge) first. Only one app at a time can hold the headphones' control channel.

### Install

```sh
App/install.sh
```

This builds a Release app, signs it, puts it in `/Applications/Sony Connect+.app` and opens it.

It signs with a local identity from your login keychain when one exists, so macOS keeps the Bluetooth permission
across reinstalls. It checks `$SIGN_IDENTITY` first, then "SonyConnectPlus Local Signing", then "Notchy Pro Local
Signing". Without any of these it keeps the ad-hoc signature, and macOS asks for Bluetooth permission again after
every install.

### Demo mode

Click **Try the Demo**, or turn on the `-demo` argument in the scheme (Product › Scheme › Edit Scheme ›
Arguments). This runs the whole app, real protocol code included, against a simulated WH-1000XM5. It doesn't use
Bluetooth.

Debug builds also accept these arguments, which help with taking screenshots:

| Argument | Effect |
|---|---|
| `-demoState ambient,custom` | Applies the listed states. Choices: `ambient`, `nc`, `off`, `custom`, `bright`, `pinned`, `error`, or `cycle` (steps through the EQ presets). |
| `-demoWindow 420x900` | Sets the window size. |
| `-demoAppearance dark` | Forces light or dark. Only works together with `-demoWindow`. |
| `-demoPanel` | Shows the menu-bar panel in the window. |
| `-demoDisconnected` | Opens on the disconnected screen. |

## Product images

Each model has an image in `SonyConnectPlus/Assets.xcassets`, named after the model ("wh-1000xm5"). Other colours
of the same model add a suffix: `-silver`, `-blue` or `-pink`.

- **Choosing the image:** on v2 headsets the app asks the headset for its colour (`04 03`) and picks the matching
  image. The colour can also be set by hand under the info button.
- **Making a silver image:** `Tools/recolor-silver.swift` makes one from a black render. That's how
  `wh-1000xm5-silver` was made.

## Test

```sh
cd App/SonyKit && swift test
```

The tests compare every frame against the golden fixtures the C++ client was checked against. They also include
Swift versions of the C++ client's behaviour tests (XM4 v1 layouts, WH-ULT900N multipoint, WH-1000XM6 noise
control and ten-band EQ), plus extra cases for the XM5 and the earbuds.
