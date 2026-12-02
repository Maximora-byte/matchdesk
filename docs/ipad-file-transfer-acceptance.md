# iPad 文件传输验收

在 Windows 测试主机上准备 Python 3.11 或更新版本、至少 3 GiB 可用空间，以及已连接的 iPad。一次验收使用同一张设备卡的 RustDesk 文件入口。将测试数据放在单独的目录中。

```powershell
python scripts/ipad-file-transfer-fixture.py generate D:/matchdesk-test/send
```

目标目录必须尚未存在。默认生成一个 1 GiB 文件和 1,000 个 4 KiB 文件，小文件路径含中文和空格。需要快速复现时，可指定 `--large-mib 4 --small-count 10`。

1. 在 iPad 文件页面下载整个目录。逐项确认中文文件名和空格正常显示。
2. 从 iPad 上传下载得到的目录到 Windows 的独立位置，保留源文件。
3. 在 Windows 运行比较命令，记录是否所有路径与 SHA-256 均一致。
4. 分别复验覆盖、传输中断和目标磁盘空间不足。使用隔离的测试目录和有配额的测试卷记录客户端提示。恢复或重新传输后再次核对文件。

```powershell
python scripts/ipad-file-transfer-fixture.py verify D:/matchdesk-test/send D:/matchdesk-test/received
```

比较命令收到不同路径、文件缺失、额外文件或 SHA-256 不同时会退出失败。实际验收记录应包含 iPadOS 版本、PR 提交、连接方式、两个方向的结果，以及中断后的重试选项。
