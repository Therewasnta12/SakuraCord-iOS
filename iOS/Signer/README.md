# Built-in signer

Signs a SakuraCord release with the user's Apple ID and installs it over the running app: an update, or the
installed version again to renew its signature. Account setup is in **Settings › Experimental › Built-in
Signer**; updating, re-signing and the automatic options are in **Settings › Software Updates**
(`iOS/Overrides/Views/Settings/SoftwareUpdatesSettingsPage.swift`). The model and the automatic run live in
`iOS/Sources/SakuraCord/Platform/PadBuiltInSigner.swift`.

## How it works

| Step | Where |
| --- | --- |
| Apple ID sign-in, certificate, app ID and profile, signing, install | the [`isideload`](https://github.com/nab138/isideload) crate, driven from `sakura_signer/src/lib.rs` |
| Anisette data Apple requires at sign-in | a loopback anisette v3 server (`server.rs`) that starts for a run and stops when it ends |
| Running Apple's anisette library | an AArch64 interpreter written for this project (`a64.rs`, `simd.rs`), an ELF loader (`elf.rs`) and C library stand-ins (`machine.rs`) |

Apple's library is not in this repository. On first use the app downloads Apple Music for Android from Apple
and copies `libstoreservicescore.so` and `libCoreADI.so` out of it.

Installing over the running app needs two things from the user: a pairing file made on a computer, and a
loopback VPN app such as StosVPN switched on, so the app can reach the device's install service at `10.7.0.1`.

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
