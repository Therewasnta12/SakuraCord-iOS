# This port is still in beta
please do not download any other iOS iPA files for Sakuracord claiming that its a download of this repo, this is the offical one that you can actually trust and is open source 

> [!IMPORTANT]
> This is a port of SakuraCord to iOS. It is touch-first on iPhone, and also works with a mouse and keyboard(if running via a iOS sim).
> It is a very early build, so expect UI issues.
> To compile it yourself, see [Build from source](#build-from-source).

---

## A Discord client that belongs on iOS

SakuraCord preserves the visual language and feeling of Discord, then
reimagines the experience through Liquid Glass and native iOS design instead
of wrapping the web app in an Electron runtime.

The result keeps Discord's familiarity while looking and behaving like a native
Mac app.

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🌸 Native by design</h3>
      SwiftUI surfaces, real iOS menus, shortcuts, settings, and
      Liquid Glass presentation.
    </td>
    <td width="50%" valign="top">
      <h3>⚡ Responsive conversations</h3>
      Native timeline rendering, bounded media work, and shared caches keep
      conversations responsive.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎙️ Voice and video</h3>
      Native device controls, guild voice, direct-message calls, Opus audio,
      H.264 video, voice-server migration, and DAVE support.
    </td>
    <td width="50%" valign="top">
      <h3>✨ Rich Discord content</h3>
      Embeds, Components V2, modals, stickers, GIFs, uploads, custom emoji,
      slash commands, and media previews where Discord capability gates allow.
    </td>
  </tr>
</table>

## Download

Download the [latest SakuraCord .ipa](https://github.com/Therewasnta12/SakuraCord-iOS/releases/)
for iOS 27.3 or newer, side load it via Impactor sideloader and open it.

SakuraCord is an independent project and is not affiliated with Discord.
Discord does not provide a supported third-party platform for normal-account
clients, so compatibility can change as Discord evolves.

## Build from source

You can build SakuraCord for iOS two ways. Both start by generating the app's
UIKit-backed sources from the macOS sources in `App/`, which the scripts do for
you (`iOS/tools/sync_sources`, needs Rust). Nothing in this repository is
signed in to an account: you sign in to Discord inside the app after installing it.

### With Xcode (Mac)

You need a Mac with the newest Xcode and iOS 27.3 SDK, [XcodeGen 2.46.0](https://github.com/yonaskolb/XcodeGen/releases/tag/2.46.0)
(2.49 and newer break the link), [Rust](https://rustup.rs) and Git.

```sh
git clone https://github.com/Therewasnta12/SakuraCord-iOS.git
cd SakuraCord-iOS/iOS
cargo run --release --manifest-path tools/sync_sources/Cargo.toml
xcodegen generate
open SakuraCordPhone.xcodeproj
```

In Xcode, select the **SakuraCordPhone** scheme, then under **Signing & Capabilities**
for both the app and the **SakuraCordLiveActivities** extension choose your own team
and change the bundle identifier (and the matching `group.` App Group in
`iOS/PhoneApp/SakuraCordPhone.entitlements` and `iOS/Sources/SakuraCordLiveActivityKit/LiveActivitySettings.swift`)
to ones you own. Pick an iPhone running iOS 27.3 or a simulator and press Run. From a
terminal, `xcodebuild -project SakuraCordPhone.xcodeproj -scheme SakuraCordPhone -destination 'generic/platform=iOS Simulator' build`
builds for the simulator without signing.

The app requires iOS 27.3. Install the IPA with a sideloading tool such as
[Impactor](https://github.com/claration/impactor), and keep its app extension,
which screen sharing needs. See the
[development guide](docs/DEVELOPMENT.md#ios-app) for how the port is put together.

## Contributing and support

Start with the [contributing guide](CONTRIBUTING.md) for setup, change guidelines,
verification, and pull requests. The [documentation task index](docs/README.md)
points to the owner and detailed guidance for each area.

For a bug report, include reproduction steps, expected and actual behaviour, and
the app version/release track. The [support recipe](docs/DEVELOPMENT.md#report-a-problem)
explains how to collect a support summary and sanitized diagnostics. Use the
[issue tracker](https://github.com/SakuraCordApp/SakuraCord/issues) or the
[Discord community](https://discord.gg/hWNwFXkUTP).

## Repository guide

| Path | Purpose |
| --- | --- |
| `iOS/` | **The iOS app this repository is for**, compiled with Xcode ([build](docs/DEVELOPMENT.md#ios-app)) |
| `macOS/` | The upstream macOS app, kept only as the source `iOS/` is generated from. Nothing in it is built for iOS |
| `Packages/` | Models, Discord protocol, persistence, message rendering, media, and plugin contracts |
| `Brand/` | Logos, banners, and brand metadata |
| `Config/` | Application entitlements |
| `docs/` | Canonical architecture, protocol, testing, development, and release guides |
| `script/` | Build, test, quality, packaging, and release entry points |

`macOS/` is not an iOS target: `iOS/tools/sync_sources` reads `macOS/Sources` and writes the iOS sources into `iOS/`.
The iOS app is `iOS/SakuraCordPhone.xcodeproj`, generated from `iOS/project.yml`; it links the shared libraries in `Packages/`.

`SakuraCord.xcworkspace` is a convenience entry point for the macOS sources and packages. Start with the
[documentation index](docs/README.md), then use the
[architecture guide](docs/ARCHITECTURE.md) or
[protocol baseline](docs/PROTOCOL_BASELINE.md) for deeper work.

## Follow along

<table>
  <tr>
    <td align="center" width="33%">
      <h3>Discord</h3>
      Talk with the community, share feedback, and follow day-to-day project
      conversation.<br><br>
      <a href="https://discord.gg/hWNwFXkUTP"><strong>Join the server →</strong></a>
    </td>
    <td align="center" width="33%">
      <h3>Roadmap</h3>
      Browse planned work, active development, completed features, and community
      requests.<br><br>
      <a href="https://roadmap.sakuracord.app"><strong>Explore the roadmap →</strong></a>
    </td>
    <td align="center" width="33%">
      <h3>Releases</h3>
      Read release notes and download the newest packaged build for macOS.<br><br>
      <a href="https://github.com/SakuraCordApp/SakuraCord/releases/latest"><strong>Get the latest build →</strong></a>
    </td>
  </tr>
</table>

<div align="center">
  <sub>Made for iOS with Swift, SwiftUI, and a little sakura pink(and a pebble).</sub>
</div>

# Used some partical code from @DinanathDash 's RPC fork for Sakuracord
# A frok Based off of the SakuraCord iPadOS port
