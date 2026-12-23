# Built-in signer

Signs a SakuraCord release with the user's Apple ID and installs it over the running app: an update, or the
installed version again to renew its signature. Everything, account setup included, is in **Settings › Update and
Sign**
(`iOS/Overrides/Views/Settings/SoftwareUpdatesSettingsPage.swift`). The model and the automatic run live in
`iOS/Sources/SakuraCord/Platform/PadBuiltInSigner.swift`; the release list comes from GitHub in
`PadSoftwareUpdate.swift`, and every step after picking a release runs in Rust.

## How it works

| Step | Where |
| --- | --- |
| Downloading the release's IPA, with progress | `sakura_signer/src/download.rs`; the app passes the release's IPA URL |
| Adding the user's own app icon, chosen in Appearance settings, before signing | `sakura_signer/src/icon.rs` |
| Apple ID sign-in, app ID and profile, signing, install | the [`isideload`](https://github.com/nab138/isideload) crate, driven from `sakura_signer/src/lib.rs` |
| Signing certificate | only the user's own Apple Development certificate, imported from a .p12; the team is the certificate's, and it must be a current development certificate of that team |
| Anisette data Apple requires at sign-in | public anisette v3 servers (SideStore's, or one the user enters), tried in order until one answers |
| Anisette on the device instead (Apple currently refuses it, error -29003) | a loopback anisette v3 server (`server.rs`) running Apple's library in an AArch64 interpreter written for this project (`a64.rs`, `simd.rs`), an ELF loader (`elf.rs`) and C library stand-ins (`machine.rs`) |

Apple's library is not in this repository. When the on-device server is chosen, the first run downloads Apple
Music for Android from Apple (`download.rs`) and copies `libstoreservicescore.so` and `libCoreADI.so` out of it.

The Apple ID password, pairing file, certificate and private key are kept only in the app's Keychain
(this device only, readable while unlocked) and reach the signer as bytes in the run's request, never as files.
Only the anisette state persists on disk, under Application Support.

Installing over the running app needs three things from the user: a pairing file made on a computer, a .p12
exported with its private key from the same Apple ID, and a loopback VPN app such as StosVPN switched on, so the
app can reach the device's install service at `10.7.0.1`.

## Build

`build.sh` produces `SakuraSigner.xcframework` (device and simulator), which the `SakuraSigner` Swift package
wraps. It needs `rustup` and Xcode. CI runs it before generating the Xcode project; neither the framework nor
`target/` is committed.

```bash
iOS/Signer/build.sh
```

## Tests

The interpreter tests run only on an Apple silicon Mac, where the host CPU is the reference. CI runs them in `build-test`:

```bash
cd iOS/Signer/sakura_signer
tests/guest/build.sh /tmp/signer-guests
SIGNER_GUEST_DIR=/tmp/signer-guests cargo test --release
```

- `native_diff` executes random and hand-picked instructions on the host CPU and in the interpreter and
  compares every register.
- `guest` runs a C program (hashing, sorting, floating point, files, `dlopen`) built for Android at three
  optimisation levels and compares its result with a native build.
- `server` drives the anisette server over real sockets against a stand-in for Apple's library.

None of them exercises Apple's own library, an Apple ID sign-in, or an install on a device.

## Credits and licences

- [isideload](https://github.com/nab138/isideload) by nab138 (MIT): Apple ID sign-in, developer services, signing, install.
- [idevice](https://github.com/jkcoxson/idevice) by jkcoxson (MIT): talking to the device.
- [apple-codesign-quick](https://github.com/Dadoum/apple-codesign-quick) by Dadoum (LGPL-2.1-or-later): code signing.
- [Provision](https://github.com/Dadoum/Provision) and [anisette-v3-server](https://github.com/Dadoum/anisette-v3-server)
  by Dadoum document how Apple's library is called and the server protocol; no code is taken from them.
- The overall approach follows [SideStore](https://github.com/SideStore/SideStore) and
  [AltStore](https://github.com/altstoreio/AltStore). No SideStore or AltStore code is used.
