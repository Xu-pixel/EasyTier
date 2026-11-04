# EasyTier Native for macOS

简体中文 | [English](README.md)

基于 **EasyTier 2.7.0 的原生 SwiftUI macOS 客户端**。布局简洁，优先使用 macOS 原生组件。

本仓库是 [EasyTier](https://github.com/EasyTier/EasyTier) 的**非官方 fork**，主要用于开发和发布原生 macOS 客户端。新增 SwiftUI 界面和一个复用原有实例管理器的 Rust 特权辅助服务。组网实现继续基于上游 EasyTier，界面不嵌入原版 Web GUI。

**[下载 macOS 版本](https://github.com/Xu-pixel/EasyTier/releases/latest)** · [客户端详细说明](easytier-macos/README.md) · [上游文档](https://easytier.cn/)

## 界面

### 网络与设备

![原生三栏主窗口：网络、设备、连接延迟](easytier-macos/docs/screenshots/main-window.png)

### 迷你窗口与菜单栏

<p>
  <img src="easytier-macos/docs/screenshots/compact-window.png" width="380" alt="迷你连接窗口">
  <img src="easytier-macos/docs/screenshots/menu-bar.png" width="260" alt="单色菜单栏图标与原生菜单">
</p>

截图来自实际使用，所提供图片中的网络名称已做遮挡。

## 本仓库新增的功能

- 原生网络列表、设备搜索、详情和设置，跟随系统浅色与深色外观。
- 主窗口、迷你窗口、菜单栏操作；窗口打开时显示 Dock 图标，关闭最后一个窗口后仅驻留菜单栏。
- 设备延迟、次要 IP 信息和缺失信息占位；实心绿点表示直连，空心绿点表示中继。
- 透明背景的单色菜单栏标志，未连接时变浅。
- 调用上游实例管理器控制真实连接；退出时等待网络实例和 TUN 释放，关闭窗口后仍可在菜单栏操作。
- 每个用户一个 launchd 特权后台；安装或更新后台时需要管理员授权，正常启停无需反复输入密码。

## 安装

当前发布包支持 **Apple Silicon（arm64）、macOS 14 及以上版本**，在 macOS 15.7.9 本机构建与验证。暂不提供 Intel 或通用架构安装包。

1. 从本仓库 Releases 下载 `EasyTier-2.7.0-arm64-notarized.zip`。
2. 解压，将 `EasyTier.app` 放入「应用程序」。
3. 打开应用，添加网络，填写并保存名称、密钥和初始节点；名称与密钥需和其他 EasyTier 节点一致。
4. 开启网络，按 macOS 提示授权安装特权辅助服务。

包内包含核心、CLI 和辅助服务，运行时不需要另装 Rust、Homebrew 或 EasyTier。发布包已完成 **Developer ID 签名及 Apple 公证**，应用附带公证票据；附件同时提供 `SHA256SUMS.txt` 和 `BUILD-INFO.txt`。

网络密钥保存在 `~/Library/Application Support/EasyTierMac/` 下的本地 TOML 文件中，权限为 `0600`，不访问钥匙串。后台路径与存储细节见[客户端说明](easytier-macos/README.md)。

## 连接行为

默认限制自动路由为组网网段，禁用出口节点使用和数据中继，关闭魔法 DNS，启用物理网卡绑定。已对本机一种 Clash 配置做过共存检查；其他路由与 DNS 配置仍可能影响连接。同一网络切换客户端前，请先停止旧客户端。

关闭窗口后应用和连接继续运行。**选择「退出 EasyTier」或按 ⌘Q，会先断开组网再退出。** launchd 后台随后保持空闲，不保留活动网络实例。

## 源码与上游维护

`macos-native-gui/v2.7.0` 分支基于上游正式标签 **`v2.7.0`**，提交为 `8b7f1f0196edb5b580829ed5f135050fb5853478`。

原生客户端位于 [`easytier-macos/`](easytier-macos/)。Rust 项目的改动包括：新增 [`easytier-native-service`](easytier/src/bin/easytier-native-service.rs) 二进制与 Cargo 构建目标，两个读取实际 TUN 接口名称的小接口，以及仅在 macOS 生效的网卡名称查询优化，避免绑定 socket 时反复枚举全部网卡索引。辅助服务调用已有 `NativeInstanceManager` 完成启停。

升级上游时，需要核对 Rust 管理接口、CLI JSON 和配置字段，成套重新构建与验证 App、CLI 和后台。开启网络时会按 SHA-256 比较包内与已安装后台；有差异时，需要先停止活动网络，再授权安装更新。不支持任意替换上游二进制。

从源码构建需要仓库指定的 Rust 工具链、`protoc`、Swift 6 和 macOS SDK：

```sh
cd easytier-macos
./scripts/build-app.sh
EASYTIER_TEST_BIN_DIR="$PWD/../target/release" swift test
```

脚本会编译三个 Rust 二进制，并在 `easytier-macos/dist/` 生成应用与 ZIP。包内 `Contents/Resources/` 包含 `CoreVersion.txt` 和 `SourceRevision.txt`，用于追溯构建来源。自动集成测试使用本机无 TUN 节点；升级上游后，还需手动验证系统路由和跨设备通信。

## 致谢与许可

感谢 [EasyTier 贡献者](https://github.com/EasyTier/EasyTier) 提供组网核心。本项目不是 EasyTier 官方发布版，保留[上游许可证](LICENSE)，应用包内也包含许可证副本。
