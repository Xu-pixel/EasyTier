# EasyTier for macOS · Build 28

[下载 Build 28](https://github.com/Xu-pixel/EasyTier/releases/tag/macos-native-gui-v2.7.0-build28) · [界面预览与安装步骤](../README_CN.md) · [English](../README.md)

发布包适用于 Apple Silicon（arm64），使用临时签名，未经 Apple 公证。macOS 可能会阻止首次打开。

macOS 14 及以上版本可用。macOS 26 及以上版本使用系统 Liquid Glass 材质显示网络卡片和操作按钮。左键点击菜单栏图标打开固定为 320 × 420 点的面板，右键点击或按住 Control 点按即可激活或关闭当前网络。蓝色双环表示已激活，灰色双环表示未激活。启停期间或配置尚未保存时无法切换。

顶部显示网络名、本机 IP 和开关。设备列表在上下边缘渐变模糊，滚到顶部或底部时，首行或末行仍清晰可见。点击本机 IP 或其他设备的整行可复制地址。错误提示仅占用网络名下方一行，悬停可查看完整信息，点击叉号可关闭提示。实心绿点表示直连，空心绿点表示中继，橙色表示正在连接。将指针停在设备上可查看完整名称、连接方式和延迟。断开后可点击网络名切换已有网络。

## 直接使用

打开「应用程序」里的 EasyTier，点击面板右上角的齿轮编辑配置。点击「+」可添加网络，填写名称、密钥和引导节点，保存后打开面板上的开关。名称和密钥必须与其他 EasyTier 节点相同。应用包含从当前仓库源码构建的 2.7.0 核心及 CLI，运行时无需安装 Rust、Homebrew 或额外核心。

- **系统隧道（默认）**：首次安装后台服务时需要 macOS 管理员授权。此后开启、断开都通过仅当前用户可访问的本地 socket 完成，不再每次提权，不保存管理员密码。开启时按 SHA-256 核对已安装后台与包内辅助程序；版本变化且后台空闲时重新安装，需要一次管理员授权。有活动实例时先提示停止网络。
- **启停逻辑**：后台直接复用原仓库 GUI 的 `NativeInstanceManager`。启动调用 `run_network_instance`，断开调用 `delete_network_instances` 并等待实例 `stop()`；确认虚拟网卡已释放后才向界面返回断开成功。失败时保留控制信息并显示错误。
- **无 TUN**：高级设置可选。使用同一后台实例管理，只组网和查看节点，不创建系统虚拟网卡。
- **首次迁移**：安装时只清理本客户端记录的早期核心进程，通过 PID、启动时间、用户及程序路径核对身份。不会自动停止其他 EasyTier 客户端。切换客户端前请自行断开旧连接。

后台由 launchd 管理；停止网络后后台保持空闲，网络实例、隧道和对应路由被释放。服务重启后不会自动连接网络。文件句柄上限设置为 65536（受系统硬上限约束）。

默认启用物理网卡绑定；显式禁用出口节点和数据中继，不替其他设备转发流量。`routes = []` 关闭自动接收远端发布的子网路由，仅保留虚拟组网网段。使用其他客户端连接同一网络前，请先停止当前客户端，避免两张隧道争用相同网段。魔法 DNS 默认关闭，可在高级设置打开。实际与 Clash 的共存情况仍取决于其路由和 DNS 设置。

关闭配置窗口后 Dock 图标隐藏，菜单栏仍可操作。选择「退出」或按 ⌘Q 时，应用会等待正在进行的启停操作结束，再停止本应用的网络实例。后台确认隧道释放后才退出，断开失败会取消退出并显示错误。网络运行时可修改引导节点。点击节点旁的粘贴按钮可替换该行，粘贴多行时每个地址会拆成独立一行。保存不会中断当前连接，新地址在下次启动网络时生效。其他设置请先停止网络再修改。

## 刷新策略

面板在前台显示设备列表时，按「高级设置」中选择的 3、5、10 或 30 秒间隔刷新。低电量模式下间隔至少为 15 秒。面板隐藏或进入设置页后，已连接时每 30 秒查询一次服务状态，低电量模式下为 60 秒。未连接时每 60 秒查询一次。系统睡眠期间暂停轮询，唤醒后恢复。

## 构建

需要 Xcode 26 或更新版本、macOS 26 或更新版本的 SDK、仓库指定的 Rust 1.95 和 `protoc`。脚本按 `Cargo.lock` 构建核心、CLI 和后台服务，再将三者打包到 `dist/EasyTier.app`，同时生成 ZIP。默认使用临时签名。

```sh
cd easytier-macos
./scripts/build-app.sh
```

可通过 `EASYTIER_BIN_DIR` 指向同一版的 `easytier-core`、`easytier-cli` 和 `easytier-native-service` 所在目录。脚本会检查核心版本是否包含 `2.7.0`。

```sh
EASYTIER_BIN_DIR="/absolute/path/to/binaries" ./scripts/build-app.sh
```

生成拖放安装的 `.dmg`（首选）：

```sh
./scripts/build-dmg.sh /absolute/path/to/EasyTier.app
```

退出旧版后打开磁盘映像，将左侧 EasyTier 拖到右侧 Applications，已有应用时选择替换。磁盘映像保留应用原有签名。

也可生成覆盖安装到「应用程序」的 `.pkg`：

```sh
./scripts/build-installer.sh /absolute/path/to/EasyTier.app
```

安装器会请求旧版应用正常断开并退出，再替换 `/Applications/EasyTier.app`，保留用户网络配置。退出失败或其他用户仍在运行应用时停止安装。安装结束后从「应用程序」重新打开并开启网络。打包脚本保留传入 App 的签名；生成的 `.pkg` 默认未签名，公开发布还需 Developer ID Installer 签名和相应公证流程。

核心基于上游正式 `v2.7.0`（`8b7f1f0196edb5b580829ed5f135050fb5853478`），增加原生客户端辅助服务与 TUN 名称读取接口；build 17 另在 macOS socket 绑定路径中使用单次 `getifaddrs` 查询网卡名称，保留物理网卡绑定，不缓存可能过期的接口信息。应用源码提交保存在 `Contents/Resources/SourceRevision.txt`，实际核心版本随包保存在 `Contents/Resources/CoreVersion.txt`，许可证副本保存在 `Contents/Resources/EasyTier-LICENSE`。

## 验证

```sh
swift test
EASYTIER_TEST_BIN_DIR="$PWD/dist/EasyTier.app/Contents/Helpers" swift test
```

Build 28 的 33 项测试包括菜单栏左右键分流、图标透明度、长列表与错误提示下的面板尺寸、设备去重、运行时保存引导节点，以及配置文件和进程管理。未提供 `EASYTIER_TEST_BIN_DIR` 时会跳过两项真实核心集成测试。它们分别检查后台实例反复启停，以及两个本地节点的连接、设备查询和退出清理。

本地双节点集成测试使用无 TUN 模式，不等同于跨设备通信或 Clash 双 TUN 验证。系统隧道需要用户在 macOS 弹窗中授权。

## 存储

- 网络配置及密钥：`~/Library/Application Support/EasyTierMac/networks/<UUID>.toml`，每个网络独立保存；不访问钥匙串。网络列表与界面参数保存在 UserDefaults。
- 早期版本已经生成的运行时 TOML 会自动恢复到网络配置文件，保留原文件，不需要重新输入密钥。
- 运行时配置、日志：`~/Library/Application Support/EasyTierMac/`；目录权限 0700、配置与日志 0600。TOML 含网络密钥。
- 后台可执行文件与日志：`/Library/Application Support/EasyTierNative/<UID>/`；日志权限 0600。服务定义：`/Library/LaunchDaemons/com.easytier.native.service.<UID>.plist`。
- 点击菜单栏面板左下角的「日志」可打开后台 `service.log`。配置导出会提示包含密钥。

开发时可用 `EasyTierMac --demo` 显式查看演示数据；发布包默认始终读取真实核心。
