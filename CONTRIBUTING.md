# Contributing to Sony Connect+

Thanks for helping! Sony Connect+ talks to Sony headphones with a reverse-engineered protocol, so the most
valuable contributions come from people with real hardware: **device reports, fixes for your model, and
testing**. Code, docs and packaging help is just as welcome.

New here? Look for issues labelled
[`good first issue`](https://github.com/ducanhdz208/SonyConnectPlus/labels/good%20first%20issue) or
[`help wanted`](https://github.com/ducanhdz208/SonyConnectPlus/labels/help%20wanted), and comment that you're
taking one so nobody duplicates the work.

## Ways to help

- **Report your headphones.** Open a [device report](https://github.com/ducanhdz208/SonyConnectPlus/issues/new?template=device_report.yml)
  saying which features work on your model and firmware. This is how the supported-devices table gets filled in.
- **Report a bug** with the [bug template](https://github.com/ducanhdz208/SonyConnectPlus/issues/new?template=bug_report.yml).
- **Fix or add support for your model.** Most model quirks are a few bytes in `App/SonyKit/Sources/SonyKit/Headphones.swift`.
- **Docs and packaging**: troubleshooting notes, release packaging.

## Building

You need macOS 26 or later and Xcode 26 or later.

- **The app:** open `App/SonyConnectPlus.xcodeproj` in Xcode and run. The **Try the Demo** button (or the `-demo`
  launch argument) runs it against a simulated WH-1000XM5, so UI work doesn't need headphones.
- **Install your build:** `App/install.sh` builds a Release copy, signs it and puts it in `/Applications`.

## Layout

| Path | What lives there |
|------|------------------|
| `App/SonyKit/Sources/SonyKit/` | Swift package: framing (`Frame.swift`), command exchange (`Session.swift`), every headset read and write (`Headphones.swift`), the RFCOMM link (`Bluetooth.swift`) and the simulated headset (`Simulator.swift`) |
| `App/SonyKit/Tests/` | Offline protocol tests and golden fixtures (no headphones needed) |
| `App/SonyConnectPlus/` | The SwiftUI app: window, menu-bar panel, Liquid Glass views |

## Tests

The protocol tests run against scripted fake headsets, so you don't need hardware:

```sh
cd App/SonyKit && swift test
```

Add a test when you change how a command is built or a reply is parsed, ideally with bytes captured from
a real device. `ScriptedTransport` in `Simulator.swift` makes a fake headset from a closure that maps each
request to its reply.

## The one protocol rule

Sony has two protocol generations, and **the same opcode can mean different things on each**. The classic
example: `0x22` reads the battery on newer (v2) headsets but **powers off** older (v1) ones like the
WH-1000XM4. So:

- Choose commands by `protocolVersion`, never by guessing.
- Only send a SET for a feature after the headset has answered its GET. `SonyHeadphones` refuses
  unconfirmed writes; keep it that way (see `probeCapabilities()`).
- Never send writes on connect or from a poll unless they're already proven safe on that generation.

If you're not sure a byte sequence is safe on a model you can't test, say so in the PR. That's fine.

## Pull requests

- Keep PRs small and focused; separate fixes from new features.
- Say **which headphones and firmware you tested on** (or that you couldn't), and include protocol hex dumps
  for new commands. **Copy Diagnostics** in the Devices card copies the multipoint exchanges as hex.
- CI runs the protocol tests and builds the app on every push and PR.

Your name stays on your commits: PRs are merged, not squashed, and authorship is kept when commits are
picked from a larger PR.
