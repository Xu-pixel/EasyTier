# EasyTier Native for macOS

[简体中文](README_CN.md) · English

Connect to an EasyTier network, check which devices are online and copy their IP addresses from the Mac menu bar. This unofficial [EasyTier](https://github.com/EasyTier/EasyTier) fork pairs a native SwiftUI and AppKit client with the EasyTier 2.7.0 core.

**[Download Build 28 for Apple Silicon](https://github.com/Xu-pixel/EasyTier/releases/tag/macos-native-gui-v2.7.0-build28)** · [Build and configuration guide](easytier-macos/README.md) · [Upstream documentation](https://easytier.cn/en/)

**macOS 14 or later · arm64**<br>
Build 28 uses an ad hoc signature and has no Apple notarization ticket. macOS may block the first launch. The app includes the core, CLI and background helper.

<p>
  <img src="easytier-macos/docs/screenshots/panel-light.png" width="320" alt="Light menu bar panel showing the local IP, network switch and online devices">
  <img src="easytier-macos/docs/screenshots/panel-dark.png" width="320" alt="Dark menu bar panel with high-contrast IP addresses">
</p>

*Light and dark appearances with sample devices. The interface is in Simplified Chinese.*

## Install and connect

1. If you are upgrading, choose **退出** in the old app. This disconnects its network.
2. Open `EasyTier-2.7.0-build28-arm64.dmg` and drag **EasyTier** to **Applications**. You can also extract the ZIP and move `EasyTier.app` there.
3. Launch EasyTier and click the double ring in the menu bar. Open the gear, enter the network name, secret and bootstrap peers, then choose **保存** (Save) and **完成** (Done). The name and secret must match the other nodes.
4. Turn on the switch. macOS asks for administrator approval when it installs or updates the background helper.

## Menu bar controls

<img src="easytier-macos/docs/screenshots/status-active.png" width="20" alt="Blue ring"> **Enabled** &nbsp;&nbsp; <img src="easytier-macos/docs/screenshots/status-inactive.png" width="20" alt="Gray ring"> **Disabled**

| Action | Result |
| --- | --- |
| Click the icon | Open the fixed-size panel. The device list scrolls independently. |
| Right-click or Control-click the icon | Start or stop the selected network without opening the panel. |
| Click the local IP or a device row | Copy the IPv4 address. A dash indicates that no address is available. |
| Hover over a device | See the full name, connection type and latency. A solid green dot means direct, a hollow green dot means relayed, and orange means connecting. |
| Click the gear | Edit the network or add one with **+**. You can paste one bootstrap address per line while connected. Changes apply on the next start. |

To switch saved networks, disconnect first and click the network name. Closing the panel or settings keeps the connection running. **退出** or **⌘Q** disconnects before quitting. If disconnection fails, the app stays open and shows the error.

## Network defaults and storage

The default configuration binds to physical interfaces, limits automatic routes to the overlay network and leaves exit-node use, traffic forwarding for other devices and Magic DNS off. Stop any other client connected to the same network before switching to this one.

The app stores each network secret in a local TOML file under `~/Library/Application Support/EasyTierMac/networks/` with permissions `0600`. Exported configurations include the secret. See the [client guide](easytier-macos/README.md) for storage paths, logs and helper behavior.

## Build from source

Use Xcode 26 or later with the macOS 26 SDK or newer, the [pinned Rust toolchain](rust-toolchain.toml) and `protoc`. The deployment target is macOS 14. Liquid Glass controls are available on macOS 26 and later.

```sh
cd easytier-macos
./scripts/build-app.sh
./scripts/build-dmg.sh
EASYTIER_TEST_BIN_DIR="$PWD/dist/EasyTier.app/Contents/Helpers" swift test
```

The scripts write the app, ZIP and DMG to `easytier-macos/dist/`. The integration tests use local nodes without TUN. System routing and cross-device connectivity require separate checks.

## Upstream and license

The [native client](easytier-macos/) is based on [upstream v2.7.0](https://github.com/EasyTier/EasyTier/tree/v2.7.0). The [Rust helper](easytier/src/bin/easytier-native-service.rs) uses the upstream `NativeInstanceManager` to start and stop networks. The fork also exposes TUN interface names and optimizes macOS interface lookup.

Thanks to the [EasyTier contributors](https://github.com/EasyTier/EasyTier). The [upstream license](LICENSE) applies and is included in the app bundle.
