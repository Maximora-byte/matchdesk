# RustDesk 与 Moonlight iPad 原型

连接页保存一台 Windows 电脑的两个地址。远程控制使用 RustDesk 设备 ID 及应用当前的 ID Server、Relay Server 和公钥配置。游戏串流使用同一台 Windows 的 Sunshine 局域网或私网地址。两个入口都留在 Runner 应用中。第一次串流由内嵌 Moonlight 显示配对 PIN，配对后选择 Desktop 或已发布的游戏。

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

## 同一 Windows 主机的验收

1. 在原型内确认使用你的上海 RustDesk ID、Relay 和公钥设置。把这台 Windows 的 RustDesk ID 填入电脑卡片。点击远程控制并确认会话画面，然后断开并回到连接页。
2. Windows 上可用 `scripts/check-ipad-prototype-host.ps1` 检查 RustDesk 服务和 Sunshine 的 GameStream 端点。开发机的 portable Sunshine 使用单独配置运行，当前监听本地回环。真机配对前，需要为本机 Sunshine 管理页完成强凭据设置，并让 iPad 能经专用局域网或私网访问 GameStream。管理端口留在本机。
3. 在同一电脑卡片填入该 Windows 的 Sunshine IP 或本地主机名。点游戏串流，在 Windows 的 Sunshine 管理页确认首次配对 PIN，选择 Desktop 或游戏，核实音视频和输入。
4. 退出游戏画面，按原生页面的返回按钮回到 RustDesk 页。重新进入远控和串流各一次，确认连接地址与配对状态保留。

RustDesk 服务器承载第一条连接。Moonlight 直连 Windows GameStream 服务，测试时用同一局域网或已建立的加密私网。
