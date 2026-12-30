# EasyTier Native for macOS

简体中文 · [English](README.md)

在 Mac 菜单栏里连接 EasyTier 网络、查看在线设备、复制 IP 地址。本项目是 [EasyTier](https://github.com/EasyTier/EasyTier) 的非官方分支，使用 SwiftUI 和 AppKit 构建原生界面，内置 EasyTier 2.7.0 核心。

**[下载 Apple Silicon 版 Build 28](https://github.com/Xu-pixel/EasyTier/releases/tag/macos-native-gui-v2.7.0-build28)** · [构建与配置说明](easytier-macos/README.md) · [上游文档](https://easytier.cn/)

**macOS 14 及以上 · arm64**<br>
Build 28 使用临时签名，未经 Apple 公证，macOS 可能会阻止首次打开。安装包已包含核心、命令行工具和后台服务。

<p>
  <img src="easytier-macos/docs/screenshots/panel-light.png" width="320" alt="浅色菜单栏面板，显示本机 IP、网络开关与在线设备">
  <img src="easytier-macos/docs/screenshots/panel-dark.png" width="320" alt="深色菜单栏面板，设备 IP 使用高对比度文字">
</p>

*浅色和深色模式下的菜单栏面板，截图使用演示数据。*

## 安装与首次连接

1. 如果已安装旧版，先在旧版里选择「退出」。这会断开当前网络。
2. 打开 `EasyTier-2.7.0-build28-arm64.dmg`，将 **EasyTier** 拖到「应用程序」。也可以下载 ZIP，解压后将 `EasyTier.app` 移到该目录。
3. 启动应用，点击菜单栏双环图标，点右上角齿轮。填写网络名称、密钥和引导节点，依次点击「保存」和「完成」。名称和密钥要与其他节点一致。
4. 打开网络开关。首次安装或更新后台服务时，macOS 会请求管理员授权。

## 菜单栏操作

<img src="easytier-macos/docs/screenshots/status-active.png" width="20" alt="蓝色双环"> **已激活** &nbsp;&nbsp; <img src="easytier-macos/docs/screenshots/status-inactive.png" width="20" alt="灰色双环"> **未激活**

| 操作 | 效果 |
| --- | --- |
| 点击图标 | 打开固定大小的面板。设备多时在列表内滚动。 |
| 右键点击或按住 Control 点按图标 | 直接激活或关闭当前网络。 |
| 点击本机 IP 或其他设备的整行 | 复制 IPv4 地址。显示「—」时暂无可复制的地址。 |
| 指针停在设备上 | 查看完整设备名、连接方式和延迟。实心绿点表示直连，空心绿点表示中继，橙色表示连接中。 |
| 点击齿轮 | 编辑网络，或点击「+」添加网络。连接期间也可按每行一个地址批量粘贴引导节点，保存后下次启动网络时生效。 |

切换已保存的网络前，先断开当前网络，再点网络名。关闭面板或配置窗口后，网络继续运行。选择「退出」或按 ⌘Q 会先断开网络，断开失败时应用会取消退出并提示错误。

## 网络默认值与存储

默认绑定物理网卡，仅自动接收组网网段的路由，关闭出口节点、为其他设备中继流量和魔法 DNS。切换客户端前，请先断开另一客户端上的同一网络。

每个网络的密钥保存在 `~/Library/Application Support/EasyTierMac/networks/` 下独立的 TOML 文件中，权限为 `0600`。导出的配置也包含密钥。存储路径、日志和后台服务详见[客户端说明](easytier-macos/README.md)。

## 从源码构建

需要 Xcode 26 或更新版本、macOS 26 或更新版本的 SDK、[仓库指定的 Rust 工具链](rust-toolchain.toml) 和 `protoc`。应用最低支持 macOS 14，macOS 26 及以上版本会使用系统 Liquid Glass 控件。

```sh
cd easytier-macos
./scripts/build-app.sh
./scripts/build-dmg.sh
EASYTIER_TEST_BIN_DIR="$PWD/dist/EasyTier.app/Contents/Helpers" swift test
```

应用、ZIP 和 DMG 生成在 `easytier-macos/dist/`。集成测试使用本机无 TUN 节点，系统路由和跨设备通信需要单独验证。

## 上游与许可

[原生客户端](easytier-macos/) 基于[上游 v2.7.0](https://github.com/EasyTier/EasyTier/tree/v2.7.0)。[Rust 后台服务](easytier/src/bin/easytier-native-service.rs) 调用上游的 `NativeInstanceManager` 启停网络。本分支还提供 TUN 接口名称读取功能，并优化了 macOS 下的网卡查询。

感谢 [EasyTier 贡献者](https://github.com/EasyTier/EasyTier)。本项目沿用[上游许可证](LICENSE)，应用包内也包含许可证副本。
