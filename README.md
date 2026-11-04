# EasyTier Native for macOS

[简体中文](README_CN.md) | English

A minimal, native **SwiftUI macOS client for EasyTier 2.7.0**, with a clean layout and native macOS controls.

This repository is an **unofficial fork of [EasyTier](https://github.com/EasyTier/EasyTier)**, focused on the macOS desktop experience. It adds a SwiftUI app and a small privileged Rust helper that reuses EasyTier's existing instance manager. The networking implementation remains based on upstream EasyTier; this app does not embed the original web GUI.

**[Download the macOS release](https://github.com/Xu-pixel/EasyTier/releases/latest)** · [Client documentation](easytier-macos/README.md) · [Upstream documentation](https://easytier.cn/en/)

## Screenshots

### Networks and devices

![Native three-column window with networks, devices and connection latency](easytier-macos/docs/screenshots/main-window.png)

### Compact window and menu bar

<p>
  <img src="easytier-macos/docs/screenshots/compact-window.png" width="380" alt="Compact connection window">
  <img src="easytier-macos/docs/screenshots/menu-bar.png" width="260" alt="Monochrome menu bar icon and native menu">
</p>

Screenshots were supplied from actual use; network names have been obscured in the supplied images.

## What this fork adds

- Native network list, device search, details and settings, with light and dark appearances.
- A compact window, menu bar controls and a Dock icon while a window is open. Closing the last window leaves the app in the menu bar.
- Device latency, subtle IP addresses and placeholders for missing information. Filled green dots indicate direct connections; hollow green dots indicate relay connections.
- A transparent monochrome menu bar mark that becomes lighter while disconnected.
- Real connection control through the upstream instance manager. Quitting waits for the network and TUN interface to stop; closing a window keeps the app available in the menu bar.
- One privileged launchd helper per user. Administrator authorization is needed for installation or helper updates, rather than every connection toggle.

## Install

This release supports **Apple Silicon (arm64), macOS 14 or newer**. It was built and locally tested on macOS 15.7.9. Intel and universal packages are not included.

1. Download `EasyTier-2.7.0-arm64-notarized.zip` from this repository's Releases page.
2. Extract it and move `EasyTier.app` to Applications.
3. Open the app, add a network, and save its name, secret and initial peers. Use the same name and secret as your other EasyTier nodes.
4. Enable the network and authorize installation of the privileged helper when macOS asks.

The app bundles the core, CLI and helper. No separate Rust, Homebrew or EasyTier installation is needed to run it. The release is **Developer ID signed and notarized by Apple**, with a stapled notarization ticket. `SHA256SUMS.txt` and `BUILD-INFO.txt` accompany the archive.

Network secrets are stored in local TOML files with mode `0600`, under `~/Library/Application Support/EasyTierMac/`; they are not stored in Keychain. See the [client documentation](easytier-macos/README.md) for service paths and storage details.

## Connection behavior

The default configuration limits automatic routes to the overlay network, disables exit-node use and data relaying, and leaves Magic DNS off. Physical-interface binding is enabled. Clash coexistence was checked with one local configuration; routing and DNS choices in other configurations can still affect connectivity. Stop another EasyTier client before using this one for the same network.

Closing a window keeps the app and connection running. **Quit EasyTier / ⌘Q disconnects the network before exiting.** The launchd helper then stays idle without an active network instance.

## Source and maintenance

The branch `macos-native-gui/v2.7.0` is based on upstream tag **`v2.7.0`**, commit `8b7f1f0196edb5b580829ed5f135050fb5853478`.

The native client lives in [`easytier-macos/`](easytier-macos/). Changes in the Rust project consist of the new [`easytier-native-service`](easytier/src/bin/easytier-native-service.rs) binary, its Cargo target, two small accessors for the actual TUN interface name, and a macOS-only interface lookup optimization that avoids repeated interface-index scans while binding sockets. The helper calls the existing `NativeInstanceManager` for start and stop.

Upstream upgrades require reviewing the Rust management interfaces, CLI JSON and configuration schema, then rebuilding and testing the app and helper together. The app compares the bundled and installed helper's SHA-256 when starting a network; a changed helper is installed after active networks have stopped and macOS authorization has been granted. Arbitrary upstream binary replacement is not supported.

To build from source, use the Rust toolchain pinned by this repository, `protoc`, and Swift 6 with a macOS SDK:

```sh
cd easytier-macos
./scripts/build-app.sh
EASYTIER_TEST_BIN_DIR="$PWD/../target/release" swift test
```

The script builds all three Rust binaries and packages the app and ZIP in `easytier-macos/dist/`. The app includes `CoreVersion.txt` and `SourceRevision.txt` in `Contents/Resources/` for provenance. Automated integration tests use local nodes without TUN; system-route and cross-device behavior also need manual verification after an upstream upgrade.

## Credits and license

Thanks to the [EasyTier contributors](https://github.com/EasyTier/EasyTier) for the networking core. This fork is not an official EasyTier release. The repository retains the [upstream license](LICENSE), and the application bundle includes a copy.
