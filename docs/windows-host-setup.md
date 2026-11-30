# RustDesk Windows 主机安装包

安装包适用于 Windows x64。它从固定的官方发布地址下载缺少的组件并核对 SHA-256，首次安装缺少组件时需要联网。已有的 RustDesk 不会被替换，上海服务器和设备配置继续由原客户端使用。第一次在新电脑上装 RustDesk 时，请在客户端导入自己的服务器配置。

## 一次授权，后台运行

1. 运行 `WindowsHost-x64-Setup.exe`，允许安装程序注册后台服务。
2. 在开始菜单打开 **RustDesk Windows Host**。如果 Tailscale 显示需要登录，打开它的托盘客户端并完成官方浏览器登录。应用会显示可供 iPad 使用的 Windows Tailnet IPv4。
3. 点 Sunshine 的本机管理页按钮。首次使用新管理实例时，创建自己的管理员账号。随后在 iPad App 的 Windows PC 卡片里填 Windows Tailnet IPv4，点 **Game streaming** 并用 Sunshine 管理页完成首次 PIN 配对。

后续启用后台服务自动启动，并复用 Tailscale 的设备身份和 Sunshine 的配对状态。设备授权过期或手动退出账号后，需要再次授权。

新装的 Sunshine 服务使用官方服务程序。串流防火墙规则仅面向检测到的 Tailscale 接口，管理页保留在本机。检测不到组网接口时，安装流程保留本机管理访问，可在接口出现后再次运行安装包。已有 Sunshine 服务继续使用自己的配置和防火墙规则。

卸载会移除主机入口及该安装包管理的 Sunshine 服务和规则。RustDesk、Tailscale 及已保存的配置会保留。

## 构建和验证

在 Windows 上准备 Inno Setup 6.4.3 后运行 `packaging/windows-host/Build-WindowsHost.ps1 -IsccPath <ISCC.exe>`。输出在 `dist/windows-host`。GitHub Actions 在一次性 Windows runner 上验证安装、自动启动、重复安装和卸载。真实 Tailnet 入网、PIN 配对及硬件串流需要用实际设备验收。
