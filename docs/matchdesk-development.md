# MatchDesk 开发指南

## 开发主线

`prototype/matchdesk-brand` 是 GitHub 默认分支，也是 MatchDesk 唯一的开发主线。从该分支创建短期工作分支，并将 PR 提交到该分支。已有原型分支保留各阶段的历史。

首次克隆时执行以下命令。

```sh
git clone --recurse-submodules https://github.com/Maximora-byte/matchdesk.git
cd matchdesk
```

已有开发副本使用 `build` 指向 MatchDesk。可以用 `git remote set-url build https://github.com/Maximora-byte/matchdesk.git` 更新旧地址。直接克隆的副本在下面的命令中用 `origin`。

```sh
git fetch build
git switch -c work/my-change build/prototype/matchdesk-brand
git submodule update --init --recursive
```

## 提交前验证

在仓库根目录执行以下命令。快速检查只需要 Python 3，运行现有的 Windows Moonlight 打包测试和唤醒中继测试。Windows 也可使用 `py -3 -B scripts/check-matchdesk.py`。

```sh
git diff --check
git diff --cached --check
python3 -B scripts/check-matchdesk.py
```

快速检查在指向开发主线的 PR 和主线推送时运行。PR 检查也会检查整个 PR 相对于目标分支的空白字符问题。按改动范围补充下表的验证，并在 PR 中记录实际结果。

| 改动范围 | 验证入口 |
| --- | --- |
| Rust 核心和 Flutter 桌面客户端 | [CI](../.github/workflows/ci.yml)、[Flutter CI](../.github/workflows/flutter-ci.yml) 和 [MatchDesk 客户端预览](../.github/workflows/matchdesk-client-preview.yml) |
| Android 内嵌播放 | [MatchDesk 客户端预览](../.github/workflows/matchdesk-client-preview.yml)，在目标设备验证连接、播放和输入 |
| iOS 与 iPadOS | 手动运行 [IPA 构建](../.github/workflows/ipad-prototype.yml)，在目标设备验收 |
| Windows 主机安装与卸载 | [Windows 主机打包](../.github/workflows/windows-host-bundle.yml) 和 [主机验收](windows-host-setup.md) |
| Unix 无人值守 | [Unix 主机检查](../.github/workflows/matchdesk-unattended-unix.yml) 和 [目标主机验收](matchdesk-unattended.md) |
| 隐私显示、唤醒中继与 Sunshine | [隐私与中继检查](../.github/workflows/matchdesk-parity-checks.yml)、[进阶主机检查](../.github/workflows/matchdesk-advanced-checks.yml) 和 [Sunshine 编译检查](../.github/workflows/matchdesk-sunshine-strict-build.yml) |
| Linux 开发镜像 | [镜像构建与工具检查](../.github/workflows/verify-linux-build-image.yml) |

同一 PR 的新提交触发 Rust 或 Flutter 检查时，会取消该工作流正在运行的旧任务。只改文档或其他工作流时，通用 Rust CI 跳过该次改动。Flutter PR 测试和 iOS/iPadOS IPA 构建只生成各自使用的桥接产物，多端客户端预览仍生成两套。

客户端预览、主机打包和专项检查在开发主线推送命中各自的路径筛选时运行。涉及打包、跨平台或真机行为的 PR 应附上对应的验证记录。[平台支持矩阵](matchdesk-platforms.md)

## 提交与评审

- 按 [仓库代码约定](../AGENTS.md) 提交小而可验证的变更。使用 `git commit -s` 添加开发者来源声明。上游协作流程见 [RustDesk 贡献指南](CONTRIBUTING-ZH.md)。
- 按 [PR 模板](../.github/PULL_REQUEST_TEMPLATE.md) 记录变更、实测结果和回滚方法。GitHub 若未自动填充模板，可以复制模板内容。涉及安装、权限、平台能力或发布命令时，更新对应的使用文档。
- 生成的打包产物放在 `dist/`。配置示例使用占位值，凭据保存在本地配置或 CI secrets 中。
