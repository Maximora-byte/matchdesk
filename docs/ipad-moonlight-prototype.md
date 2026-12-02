# MatchDesk iPhone 与 iPad 客户端

连接页保存一台 Windows 电脑的两个地址。远程控制使用 RustDesk 设备 ID 及应用当前的 ID Server、Relay Server 和公钥配置。游戏串流使用同一台 Windows 的 Sunshine 局域网或私网地址。两个入口都在 MatchDesk 应用中。第一次串流由内嵌 Moonlight 显示配对 PIN，配对后选择 Desktop 或已发布的游戏。

从旧版原型升级时，请先在 Sunshine 主机端撤销旧的 iPad 配对，再用新 PIN 配对。新版将新身份存入设备绑定的钥匙串，并在启动时清理与旧身份匹配的共享文件。如果旧配对文件曾被复制，主机端撤销配对才能让这些副本失效。请自行清理曾经移动、重命名或备份的私钥文件。

## 在 macOS 准备原型

本原型沿用 RustDesk 1.5.3 的 iOS 构建环境。需要 Mac、Xcode、CocoaPods、Flutter 3.24.5、Python 3、Rust iOS 工具链、上游生成的 bridge 文件，以及 vcpkg 的 arm64-ios 依赖。上游配置位于 .github/workflows/bridge.yml 和 .github/workflows/flutter-build.yml 的 build-rustdesk-ios 作业。准备前使用专门的原型检出目录。

```sh
git submodule update --init --recursive
python3 -m venv .venv
. .venv/bin/activate
python3 -m pip install openstep-parser==2.0.3
python3 scripts/prepare-ipad-moonlight.py
```

准备脚本下载固定提交的 Moonlight iOS 和子模块，应用嵌入补丁，并把 Moonlight 的原生文件、iPad storyboard、Core Data 模型和依赖加入现有 Runner。生成的 vendor 目录位于 flutter/ios/.moonlight，工作副本的 Xcode project、bridging header 和 Info.plist 会更新。需要自有签名标识时，给准备脚本传入 `--bundle-id <your-bundle-id>`，或在 Xcode 的 Signing & Capabilities 里配置自己的 Team 和标识。

将与 RustDesk 1.5.3 构建匹配的上游 `bridge-artifact` 文件按归档目录解压到仓库根目录。使用上游作业的 vcpkg 提交及 Rust 版本。RustDesk 的 iOS 工程在下列路径查找设备静态库。

```sh
rustup target add aarch64-apple-ios
cargo build --locked --features flutter,hwcodec --release --target aarch64-apple-ios --lib
cd flutter
flutter pub get
flutter build ios --release --no-codesign
```

签名后可以从 flutter/ios/Runner.xcworkspace 选择真实 iPad 运行。Windows 上的配置检查无法验证 iOS 编译或签名。

## 在应用内用 Tailscale 串流

Tailnet 版本保留上海 RustDesk 桌面入口和原有局域网串流。Windows 运行 Sunshine 和已登录的 Tailscale 服务。iPad 从 Windows PC 卡片选择 **Tailscale (in-app)**，输入 Windows 的 Tailnet IPv4 地址，然后用 **Sign in to Tailscale** 在浏览器认证一次。iPad 版的内嵌节点会作为一台新设备出现在 Tailnet 中。若管理员启用了设备审批，需要先批准该节点。用户回到 App 后可以刷新状态。

测试时使用 Sunshine 的默认端口。Windows 只对这台 iPad 的 Tailnet 地址放行串流 TCP 47984、47989、48010 和 UDP 47998、47999、48000、48002、48010。Sunshine 的 47990 管理端口留在本机。确认 Windows 与 iPad 可以直连，再测 PIN 配对、画面、声音、输入、返回 MatchDesk 和再次连接。

在当前的 macOS 构建流程里，使用 Go 1.27.1：

```sh
bash scripts/build-ipad-tailnet.sh
python3 scripts/prepare-ipad-moonlight.py --tailnet
```

切换构建类型时，从未生成过 Xcode 工程的检出目录运行准备命令。此功能使用 App 内的 Tailnet 节点和回环转发，iPad 安装普通侧载 IPA 时无需添加系统 VPN 扩展。每次只转发一个前台 Moonlight 会话。Sunshine 使用非默认端口时，请先用原有局域网路由测试。
## User-configured connections

| Connection | Setup |
| --- | --- |
| RustDesk over LAN | Enable direct IP access on the Windows host and connect from the iPad using its LAN IP address. Include the port if the host uses a custom direct-access port. |
| RustDesk by ID | In Network settings, enter the ID server and public key for the service you operate or use. Configure the relay on the Windows host or in your ID server's configuration. Enter the Windows RustDesk ID on the iPad. |
| Moonlight | Enter a Sunshine address reachable through the iPad's LAN or private network. Confirm the first PIN in the Sunshine interface. Keep the Sunshine management port local. |

MatchDesk releases require user configuration for ID and relay connections. RustDesk desktop and file sessions and Sunshine streams connect independently.

## Verify with one Windows host

On Windows, run `scripts/check-ipad-prototype-host.ps1 -Address <host-LAN-IP>` to check for a RustDesk-owned direct-access listener and Sunshine discovery. Pass `-DirectAccessPort` if you changed the port.

1. Clear the server fields on a test client, disconnect its WAN access and keep the LAN connected. Verify RustDesk desktop and file access using the IP address. Verify that entering an ID prompts for an ID server or host IP.
2. Connect by ID using a test server you configured. Compare registration and relay logs with the settings on the Windows host. Stop that test server, check the connection error, and repeat LAN direct access.
3. Open the Sunshine connection, confirm the PIN and verify video, audio and input. Close the stream, reopen it and confirm the pairing survives. Repeat with the ID server offline.
