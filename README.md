<div align="center">

<img src="docs/sony-connect-plus-banner.svg" alt="Sony Connect+" width="100%">

<br/>

**An unofficial, open-source macOS app for Sony headphones — Noise Cancelling, Ambient Sound, EQ, DSEE and battery, without the phone. Native Swift, Liquid Glass throughout.**

<br/>

[![Build](https://github.com/ducanhdz208/SonyConnectPlus/actions/workflows/macos.yml/badge.svg)](https://github.com/ducanhdz208/SonyConnectPlus/actions/workflows/macos.yml)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
![Platform](https://img.shields.io/badge/platform-macOS%2026%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

<br/>

[![Sponsor](https://img.shields.io/badge/Sponsor-%E2%9D%A4-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/AmitRajput-Dev)
[![Donate via Razorpay](https://img.shields.io/badge/Donate-Razorpay-3395FF?style=for-the-badge&logo=razorpay&logoColor=white)](https://razorpay.me/@amitpratapsingrajput)

<br/>

**[Features](#-features)** · **[Install](#-install)** · **[How it works](#-how-it-works)** · **[Contributing](#-contributing)** · **[Credits](#-credits)**

<br/>

<img src="docs/screenshots/light.png" width="300" alt="Sony Connect+ in Ambient mode, light appearance"> &nbsp; <img src="docs/screenshots/dark.png" width="300" alt="Sony Connect+ in Noise Canceling mode, dark appearance">

<sub>Liquid Glass over a colour field that follows the noise mode, in light and dark.</sub>

</div>

---

## Why

Sony locks headphone settings behind their mobile-only *Sound Connect* app. If you live on a laptop,
you're stuck. Sony Connect+ talks to the headphones directly over Bluetooth RFCOMM using Sony's
reverse-engineered binary protocol — no phone required.

The original [SonyHeadphonesClient](https://github.com/Plutoberth/SonyHeadphonesClient) only spoke Sony's
**first-generation** protocol, so newer headsets (WH-CH720N, XM4/XM5, WF-series, LinkBuds…) just timed
out on connect. [SonyBridge](https://github.com/AmitRajput-Dev/SonyBridge) added full **second-generation ("v2") protocol**
support, and Sony Connect+ rewrites it as a **macOS-only native Swift app**: the protocol, the Bluetooth link and the UI are all Swift, with no C++
core or bridge. The cross-platform C++ version (macOS, Windows, Linux) lives on in the
[upstream repo](https://github.com/AmitRajput-Dev/SonyBridge).

## ✨ Features

- 🎚️ **Ambient Sound Control** — Noise Cancelling · Ambient Sound (0–20 levels) · Off
- 🗣️ **Focus on Voice** passthrough
- 🎛️ **Equalizer** — every preset's curve on the faders, morphing smoothly as you switch, and a **Custom** mode you drag like a mixer: 5 bands + Clear Bass (10 bands on the WH-1000XM6)
- ✨ **DSEE** — Sony's audio upscaling for compressed sources
- 🔋 **Battery level** — live percentage, including **per-earbud + case** for TWS models
- 🎧 **Codec & firmware** readout
- 🧩 **Capability-gated extras** — Auto Power-Off · Speak-to-Chat · Adaptive Volume (only shown when your device supports them)
- 🖼️ **Device hero image** — your model, in its own colour (read from the headset, or picked by hand)
- 🔄 **Live button sync** — changes made on the headset reflect in the app
- 🔌 **Auto-connect** to your already-paired Sony headset
- ⏻ **Power off** — turn the headphones off from the window or the menu bar, like the phone app
- 🍫 **Menu-bar quick controls** — click the menu-bar icon for mode, ambient level, Focus on Voice, EQ preset, battery and playback pinning without opening the window
- ↔️ **Resizable window** — a tall single column by default; widen it past 760pt for a two-column layout
- 📱 **Multipoint** — see which devices are connected, switch playback between them, pin playback to this Mac, and turn "Connect to 2 devices" on or off
- 🧬 **Dual-protocol** — auto-detects and speaks either protocol generation
- 🫧 **Liquid Glass** — glass cards and controls over a backdrop tinted by the noise mode; follows light and dark
- 🧪 **Demo mode** — try every screen against a simulated WH-1000XM5, no headphones needed

<details>
<summary><b>📸 More screenshots</b></summary>
<br/>

**Wide window (two columns), Custom equalizer**

<img src="docs/screenshots/wide.png" width="100%" alt="Two-column window with the custom equalizer">

**Menu-bar panel**

<img src="docs/screenshots/panel.png" width="320" alt="Menu-bar quick controls">

<sub>Captured from the app's demo mode; the device list shows the simulator's names.</sub>
</details>

## 📥 Install

Sony Connect+ needs **macOS 26 or later** and runs on Apple Silicon and Intel.

### Download

1. Download [**SonyConnectPlus.zip**](https://github.com/ducanhdz208/SonyConnectPlus/releases/latest/download/SonyConnectPlus.zip), unzip it and move **Sony Connect+** to Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time: go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow Bluetooth when macOS asks.

### Build from source

This needs **Xcode 26 or later**.

```sh
git clone https://github.com/ducanhdz208/SonyConnectPlus.git
SonyConnectPlus/App/install.sh
```

The script builds a Release app, signs it, installs it to `/Applications/Sony Connect+.app` and opens it. See
[App/README.md](App/README.md) for signing, demo mode and tests.

> 💡 **Connect your headphones in Bluetooth settings first**, then open Sony Connect+: it connects to a connected Sony
> headset by itself. Keep audio playing — Sony headsets drop the control link when idle to save power.

## 🎧 Supported headphones

| Status | Devices |
|--------|---------|
| ✅ **Verified with this app** | WH-1000XM5 |
| ✅ **Verified with the C++ client** (same protocol code, ported) | WH-CH720N, Sony ULT WEAR (WH-ULT900N) |
| 🟢 **Expected** (v2, over-ear — NC/Ambient/battery/EQ) | WH-1000XM6, WH-XB910N, WH-CH520 |
| 🟡 **v2 earbuds** (controls work; battery format differs) | WF-1000XM4, WF-1000XM5, WF-C700N, LinkBuds S |
| 🔵 **Legacy** (v1 protocol — NC/Ambient only) | WH-1000XM4, WH-1000XM3, WH-1000XM2, WH-XB900N, MDR-XB950BT |

> The Swift app has been run on a WH-1000XM5. Its protocol code is a byte-for-byte port of the C++ client, checked
> against the same test fixtures, so models that worked there should work here; per-model quirks are untested.
> Reports and PRs for other devices are very welcome.

## 🚀 Build from source

```sh
open App/SonyConnectPlus.xcodeproj
```

Then ⌘R. The protocol lives in a Swift package with its own tests:

```sh
cd App/SonyKit && swift test
```

## 🔬 How it works

Sony headphones expose a vendor RFCOMM/SPP service. Commands are framed as:

```
<START 0x3e> ESCAPE( <TYPE> <SEQ> <4-byte BE length> <PAYLOAD> <checksum> ) <END 0x3c>
```

Two protocol generations exist, distinguished by their SDP service UUID:

- **v1** — `96CC203E-…` — WH-1000XM3 and older
- **v2** — `956C7B26-…` — WH-CH720N, Sony ULT WEAR, XM4/XM5, WF-series, LinkBuds…

Sony Connect+ (`App/SonyKit`) tries v1 first, falls back to v2, and remembers which succeeded. The v2 path adds the mandatory
init handshake and per-frame host-ACK the newer devices require, plus battery, EQ and DSEE inquiry commands.
Protocol byte layouts were cross-referenced against
[**GadgetBridge**](https://codeberg.org/Freeyourgadget/Gadgetbridge)'s Sony implementation.

## 🤝 Contributing

Contributions are very welcome — especially **device reports** and **testing on real hardware**.
Start with **[CONTRIBUTING.md](CONTRIBUTING.md)** (build, tests, and the one protocol rule that matters).

- 🎧 **Have Sony headphones?** File a [device report](https://github.com/ducanhdz208/SonyConnectPlus/issues/new?template=device_report.yml): which features work on your model and firmware.
- 🐛 **Found a bug?** Use the [bug report](https://github.com/ducanhdz208/SonyConnectPlus/issues/new?template=bug_report.yml) form.
- 🌱 **First contribution?** Pick a [`good first issue`](https://github.com/ducanhdz208/SonyConnectPlus/labels/good%20first%20issue) or [`help wanted`](https://github.com/ducanhdz208/SonyConnectPlus/labels/help%20wanted) issue.
- 🔧 **Code?** Fork, branch, and open a PR. CI runs the protocol tests and builds the app on every push and PR.

## 🙏 Credits

Sony Connect+ builds directly on the work of:

- [**SonyBridge**](https://github.com/AmitRajput-Dev/SonyBridge) by AmitRajput-Dev — the C++ client this Swift app was ported from, with its v2 protocol work, hardware notes and test fixtures
- [**SonyHeadphonesClient**](https://github.com/Plutoberth/SonyHeadphonesClient) by Plutoberth, Mr-M33533K5 &amp; contributors — the original cross-platform client and protocol foundation
- [**semvis123**](https://github.com/semvis123) — the original macOS port
- [**GadgetBridge**](https://codeberg.org/Freeyourgadget/Gadgetbridge) — reverse-engineered v2 protocol reference

**Community contributors & testers:**

- [**@CrisProCrack**](https://github.com/CrisProCrack) — WH-1000XM4 (v1) connect fix
- [**@Sebsdnl**](https://github.com/Sebsdnl) — Linux/Wayland crash fix &amp; ULT WEAR support
- **u/More_Way_6784**, **@joelslaby** — WH-1000XM4 hardware testing

## ❤️ Support

If Sony Connect+ is useful to you, consider supporting the author of SonyBridge, which it is built on — it keeps the reverse-engineering going:

- 🌍 [**GitHub Sponsors**](https://github.com/sponsors/AmitRajput-Dev) — worldwide (cards, one-off or monthly)
- 🇮🇳 [**Razorpay / UPI**](https://razorpay.me/@amitpratapsingrajput) — for supporters in India

Starring the repo helps too. ⭐

## ⚠️ Disclaimer

This project is **not affiliated with, endorsed by, or connected to Sony**. It talks to your headphones
using a reverse-engineered protocol, for interoperability. Use at your own risk.

## 📄 License

[MIT](LICENSE) — original copyright retained; see [Credits](#-credits).
