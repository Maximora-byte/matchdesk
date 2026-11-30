# Windows Sunshine 严格显示隔离预览

这里提供 Sunshine 源码补丁、Windows 显示状态探测器和策略测试。MatchDesk 主机安装包保留官方 Sunshine，安装包中的实验性防窥继续使用原有显示配置逻辑。使用严格隔离需要独立构建并验证本补丁的 Sunshine。

## 构建与检查

1. 从 [Sunshine 上游](https://github.com/SunshineStream/Sunshine)检出标签 `v2026.914.233613` 对应的提交 `63d35f702ee9e362e43263742981836ec0710384`。按上游 Windows 构建流程准备该提交的子模块、MSVC、Windows SDK 和编码依赖。
2. 从 Sunshine 根目录对本目录的 `sunshine-v2026.914.233613.patch` 执行 `git apply --check --whitespace=error` 后再应用，并将 `matchdesk_strict_display.h` 复制到 Sunshine 的 `src` 目录。
3. 编译 Sunshine 的完整 Windows 发行目标。此开发包中的策略测试单独链接 Win32 `User32`，它与完整应用构建分别验收。

在 Windows 的 Visual Studio x64 开发者命令提示符，可以从本目录构建单独的只读探测器和测试。

~~~powershell
cl /nologo /std:c++20 /EHsc /W4 strict_display_probe.cpp user32.lib
cl /nologo /std:c++20 /EHsc /W4 strict_display_tests.cpp user32.lib
.\strict_display_tests.exe
~~~

## 主机配置

在有图形登录会话的测试主机上，预先配置一个已获信任的虚拟显示器，让它成为唯一活动的显示输出。探测器要求 Windows 将它标记为 `DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INDIRECT_VIRTUAL`，会报告显示器接口路径和 GDI 捕获名称。部分虚拟显示驱动会模拟 HDMI 或报告为间接有线输出，它们会被拒绝。

用 Sunshine 的启动日志核对 `device_id` 与探测器给出的 GDI 名称对应。仅在运行此补丁构建时写入下面的配置，粘贴探测器给出的十六进制设置行，再填入实际显示器 ID。Windows 接口路径里的 `#` 在 Sunshine 配置中属于注释，所以配置使用十六进制表示。启动前备好独立远程恢复入口。

~~~ini
matchdesk_strict_display = required
matchdesk_strict_monitor_path_hex = REPLACE_WITH_HEX_FROM_THE_PROBE
output_name = {01234567-89ab-cdef-0123-456789abcdef}
capture = ddx
dd_configuration_option = disabled
~~~

`matchdesk_strict_display = disabled` 恢复常规配置流程。预览模式只读取显示状态，显示切换和恢复由操作者在结束串流后单独处理。显示拓扑无法确认、虚拟屏身份不一致、存在额外活动目标或无法获取 Windows 会话显示状态时，补丁拒绝新的 `/launch` 与 `/resume`。选屏和捕获恢复会核对实际 GDI 源。输出线程不发送验证失败时的帧并停止相应会话，无图像更新期间控制线程也检查拓扑。

## 真机验收

依次验证合规虚拟屏可从已配对客户端启动及恢复串流，错误显示 ID、活动实体屏、克隆显示、系统显示 API 不可用时两类请求都被拒绝。串流中重新启用实体显示器、断开并恢复虚拟屏、锁屏、切换用户以及重启显示驱动，需要分别观察主机屏幕、客户端、连接日志和输出停止时机。

这套实现基于系统查询结果，查询与驱动配置之间没有硬件级原子边界。实际驱动、捕获与高帧率时的表现仍需在目标机器验证。测试通过前，实体显示器物理断开是对敏感画面更直接的隔离。
