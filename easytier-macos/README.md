# EasyTier for macOS

原生 SwiftUI 客户端，采用原生三栏布局：左侧 Network 列表与添加按钮，中间设备列表及搜索，右侧选中设备的地址和详情。顶部直接启停，右上角进入网络设置或切换迷你窗口。设备行统一显示名称、次要 IP 和延迟；缺少地址或延迟时显示「—」，保持行高一致。标题、搜索框与列表选中框使用统一边距，名称与 IP 左对齐、延迟固定右对齐。实心绿点表示直连，空心绿点表示中继；详情使用相同标记。完整窗口与迷你窗口共用同一个后台实例。迷你窗口整张网络卡片可点击，原生菜单直接列出网络，无额外子菜单。使用 macOS 原生分栏、列表、工具栏、开关与表单，兼容 macOS 14 及更新版本，跟随系统外观。

## 直接使用

打开 `dist/EasyTier.app`，点击 Network 旁的「+」添加网络，在设置填写名称、密钥和引导节点，保存并完成后打开顶部开关。名称和密钥必须与其他 EasyTier 节点相同。应用包含从当前仓库源码构建的 2.7.0 核心及 CLI，运行时无需安装 Rust、Homebrew 或额外核心。

- **系统隧道（默认）**：首次安装后台服务时需要 macOS 管理员授权。此后开启、断开都通过仅当前用户可访问的本地 socket 完成，不再每次提权，不保存管理员密码。开启时按 SHA-256 核对已安装后台与包内辅助程序；版本变化且后台空闲时重新安装，需要一次管理员授权。有活动实例时先提示停止网络。
- **启停逻辑**：后台直接复用原仓库 GUI 的 `NativeInstanceManager`。启动调用 `run_network_instance`，断开调用 `delete_network_instances` 并等待实例 `stop()`；确认虚拟网卡已释放后才向界面返回断开成功。失败时保留控制信息并显示错误。
- **无 TUN**：高级设置可选。使用同一后台实例管理，只组网和查看节点，不创建系统虚拟网卡。
- **首次迁移**：安装时只清理本客户端记录的早期核心进程，通过 PID、启动时间、用户及程序路径核对身份。不会自动停止其他 EasyTier 客户端。切换客户端前请自行断开旧连接。

后台由 launchd 管理；停止网络后后台保持空闲，网络实例、隧道和对应路由被释放。服务重启后不会自动连接网络。文件句柄上限设置为 65536（受系统硬上限约束）。

默认启用物理网卡绑定；显式禁用出口节点和数据中继，不替其他设备转发流量。`routes = []` 关闭自动接收远端发布的子网路由，仅保留虚拟组网网段。使用其他客户端连接同一网络前，请先停止当前客户端，避免两张隧道争用相同网段。魔法 DNS 默认关闭，可在高级设置打开。实际与 Clash 的共存情况仍取决于其路由和 DNS 设置。

关闭最后一个窗口后菜单栏仍可操作，Dock 图标隐藏；从菜单栏打开主窗口或设置时恢复 Dock 图标。最小化窗口保留 Dock 图标。选择「退出 EasyTier」或按 ⌘Q 时，先等待正在进行的启停操作结束，再停止本应用的网络实例；后台确认隧道释放后才退出。断开失败时取消退出并显示错误。后台服务保持空闲，不维持组网连接。菜单栏使用透明背景的单色 EasyTier 环形标志，跟随系统菜单栏深浅色；未连接时以 35% 不透明度显示。Dock 使用包内彩色应用图标。⌘S 保存、⌘R 刷新、⌘N 新建网络、⌘逗号打开设置。修改正在运行的网络前先停止。

GitHub Release 的 `EasyTier-2.7.0-arm64-notarized.zip` 已完成 Developer ID 签名及 Apple 公证，应用附带公证票据。当前发布包为 Apple Silicon（arm64）。下面的本地构建脚本默认使用临时签名，Developer ID 签名与公证需另行完成。

## 构建

当前源码的 build 16 调整了 GUI 刷新策略：主窗口处于前台且显示设备列表时使用设置中的刷新间隔；后台、窗口关闭或最小化、迷你窗口及设置页每 30 秒仅查询服务状态，未连接时每 60 秒查询。低电量模式下设备列表至少间隔 15 秒，后台间隔 60 秒。回到设备列表时立即刷新；系统睡眠期间暂停 GUI 轮询，唤醒后恢复。手动刷新仍读取完整设备信息；重复状态不会触发界面更新。这些调整不改变网络实例的启停行为。

build 16 及后续本地测试包使用临时签名，需要重新完成 Developer ID 签名和公证后才能发布；上面的签名说明针对现有 GitHub Release。

需要 Swift 6、macOS SDK、仓库指定的 Rust 1.95 和 protobuf 编译器 `protoc`。脚本根据当前仓库和 Cargo.lock 编译 2.7.0 核心并捆绑，生成应用与 ZIP：

```sh
cd easytier-macos
./scripts/build-app.sh
```

可以指定已经编译的 2.7.0 核心；脚本拒绝捆绑旧版本：

```sh
EASYTIER_BIN_DIR="/absolute/path/to/binaries" ./scripts/build-app.sh
```

生成拖放安装的 `.dmg`（首选）：

```sh
./scripts/build-dmg.sh /absolute/path/to/EasyTier.app
```

退出旧版后打开磁盘映像，将左侧 EasyTier 拖到右侧 Applications，已有应用时选择替换。磁盘映像保留 App 原有签名；build 16 测试版仍需重新签名、公证后才能正式发布。

也可生成覆盖安装到「应用程序」的 `.pkg`：

```sh
./scripts/build-installer.sh /absolute/path/to/EasyTier.app
```

安装器会请求旧版应用正常断开并退出，再替换 `/Applications/EasyTier.app`，保留用户网络配置。退出失败或其他用户仍在运行应用时停止安装。安装结束后从「应用程序」重新打开并开启网络。打包脚本保留传入 App 的签名；生成的 `.pkg` 默认未签名，公开发布还需 Developer ID Installer 签名和相应公证流程。

核心基于上游正式 `v2.7.0`（`8b7f1f0196edb5b580829ed5f135050fb5853478`），增加原生客户端辅助服务与 TUN 名称读取接口；build 17 另在 macOS socket 绑定路径中使用单次 `getifaddrs` 查询网卡名称，保留物理网卡绑定，不缓存可能过期的接口信息。应用源码提交保存在 `Contents/Resources/SourceRevision.txt`，实际核心版本随包保存在 `Contents/Resources/CoreVersion.txt`，许可证副本保存在 `Contents/Resources/EasyTier-LICENSE`。不是下载 2.6.4 后修改版本号。

## 验证

```sh
swift test
EASYTIER_TEST_BIN_DIR="/absolute/path/to/binaries" swift test
```

18 项单元测试覆盖 CLI 解析、配置与命令转义、参数校验、进程错误与超时、网络独立保存、配置文件权限、旧配置恢复、停止超时后的强制退出、进程身份保护以及后台仍报告实例时拒绝完成退出。另有两项集成测试：一项直接运行实际后台及原仓库实例管理器，验证三轮启停、同 UUID 幂等启动、重复实例保护及停止后后台保持空闲；另一项启动两个真实核心，校验应用生成的 TOML、通过本机 TCP 连接、读取实际设备信息、核对运行中的终端路由与中继策略，并验证进程身份恢复、停止和端口释放。未提供 `EASYTIER_TEST_BIN_DIR` 时跳过真实核心测试。

本地双节点集成测试使用无 TUN 模式，不等同于跨设备通信或 Clash 双 TUN 验证。系统隧道需要用户在 macOS 弹窗中授权。

## 存储

- 网络配置及密钥：`~/Library/Application Support/EasyTierMac/networks/<UUID>.toml`，每个网络独立保存；不访问钥匙串。网络列表与界面参数保存在 UserDefaults。
- 早期版本已经生成的运行时 TOML 会自动恢复到网络配置文件，保留原文件，不需要重新输入密钥。
- 运行时配置、日志：`~/Library/Application Support/EasyTierMac/`；目录权限 0700、配置与日志 0600。TOML 含网络密钥。
- 后台可执行文件与日志：`/Library/Application Support/EasyTierNative/<UID>/`；日志权限 0600。服务定义：`/Library/LaunchDaemons/com.easytier.native.service.<UID>.plist`。
- 右上角「更多 → 查看核心日志」可打开后台 `service.log`。配置导出会提示包含密钥。

开发时可用 `EasyTierMac --demo` 显式查看演示数据；发布包默认始终读取真实核心。
