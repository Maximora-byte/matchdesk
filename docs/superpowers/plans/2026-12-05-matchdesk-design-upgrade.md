# MatchDesk 美学与操作逻辑升级 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 MatchDesk 客户端从"RustDesk 换皮 + 串流按钮"升级为"以设备为中心、三种模式并列、状态先于数据"的统一工作台，并补齐设计 token、文案与会话层的一致性。

**Architecture:** 先建立设计 token（间距/圆角/模式色）与文案守卫；再把工作台设备模型从卡片里抽出成可复用的 `MatchDeskDevice`/`MatchDeskWorkspace`，用三个小组件（`DeviceHeader`、`ModeActionBar`、`StatusChip`）重排设备卡；然后让设备列表"点选即选中"驱动设备卡，平板/桌面改成主从布局；最后统一会话层（桌控↔串流互切、iPad 原生串流层本地化与自动隐藏）。

**Tech Stack:** Flutter 3.24.5（Dart ≥ 3.1，`useMaterial3: false`）、Rust 语言表 `src/lang/*.rs`、Objective‑C（Moonlight iOS 补丁 `flutter/ios/Runner/MoonlightEmbedded.patch`）、Python 3 检查脚本、GitHub Actions。

**Spec:** 本文第 0 节「设计诊断与目标」即规格。现状截图来自 `D:\Projects\rustDesk\reports\client-design\`。

---

## 0. 设计诊断与目标（规格）

### 0.2 问题清单（按影响排序）

| # | 级别 | 问题 | 证据 |
|---|---|---|---|
| 1 | P0 操作 | **两套设备模型互不相通**：下方列表是 RustDesk peers，上方工作台是 `_WindowsPcProfile` + 下拉框。手机上点列表 = 直接桌控，绕过串流/文件；工作台标题恒为"远程电脑"，看不出当前是哪台 | `peer_card.dart:71-80`、`windows_pc_profile_card.dart:370,423-446` |
| 2 | P0 操作 | **主操作偏置**：任何设备、任何场景都把"游戏串流"做成实心主按钮，办公用户每次找"打开远程桌面" | `windows_pc_profile_card.dart:492-526` |
| 3 | P0 操作 | **次级操作平铺**：传输文件 / 终端(beta) / 串流设置 / 在 Moonlight 中配对 / 网络唤醒混在 `Wrap` 文本按钮里，权重无差别，手机占 3 行 | `windows_pc_profile_card.dart:528-591` |
| 4 | P0 操作 | **状态缺位**：卡片大面积展示原始"远程 ID / Sunshine 地址"，却不显示在线、是否设置串流、是否要求防窥、上次用的模式 | 同上 `:448-485` |
| 5 | P0 操作 | **桌面端工作台藏在模态框**，框内再套 Card（双层边框），每次操作后关闭 | `desktop/pages/connection_page.dart:399-433,727` |
| 6 | P1 视觉 | iPad 横屏详情在左、列表在右，与 iPadOS 主从习惯相反；手机端列表被挤到首屏以下 | `connection_workspace.dart:26-60` |
| 7 | P1 视觉 | **没有设计 token**：81 处 `BorderRadius.circular` 混用 2/4/5/6/8/10/12/15/16；142 处 `fontSize` 散落 9–22；140 处 `Colors.red/green/grey` 直写；`MyTheme.button 0xFF2C8CFF`、`idColor 0xFF00B6F0` 与品牌蓝 `0xFF2355D8` 并存 | `common.dart:251-265` |
| 8 | P1 视觉 | 桌面网格卡横幅重复设备名（"在线 · Studio PC" + 底部 "Studio PC"） | `peer_card.dart:137-140` |
| 9 | P1 文案 | 术语面向工程："Sunshine 地址""在 Moonlight 中配对""IP 直接访问" | `src/lang/cn.rs` |
| 10 | P1 会话 | iPad 原生串流层文字全部硬编码英文（Back to MatchDesk / Performance overlay / Touch layout / 提示框），"Back to MatchDesk" 文字按钮常驻右上角遮挡画面 | `MoonlightEmbedded.patch`（StreamFrameViewController 段） |
| 11 | P1 会话 | 新增"启动隐私屏保"菜单项在 Dart 里硬编码简/繁中文，绕过翻译系统（全 `flutter/lib` 唯一一处 CJK 字面量） | `toolbar.dart:808-830`（分支 `feat/remote-privacy-screensaver-photo`） |
| 12 | P1 会话 | 桌控会话里无法一键切到同一台机器的串流（反方向"串流→传文件"已有） | `remote_page.dart:848` |

### 0.3 设计方向："Calm Pro"

1. **一台设备一张卡，一张卡三种模式。** 设备是名词，模式是动词：「远程桌面 / 串流 / 文件」三块等宽模式块并列，顺序固定（保护肌肉记忆），**按设备记住上次模式**并把它高亮为主操作。
2. **状态先于数据。** 卡头显示设备名 + 状态胶囊（在线/离线、未设置串流、需防窥）；ID 与地址收进"设备详情"折叠区。
3. **渐进披露。** 低频/专家操作（编辑、配对、终端、移除）进"更多操作"菜单；网络唤醒只在设备离线时浮到台面；"恢复串流"只在有可恢复会话时以横幅出现。
4. **模式色编码贯穿全链路：** 桌控＝品牌蓝、串流＝紫、文件＝青，卡片、会话层、提示保持一致。
5. **说用户的话：** "Sunshine 地址"→"串流地址"，"在 Moonlight 中配对"→"串流配对"，"游戏串流"→"串流"（办公预设同样走串流）。

### 0.4 目标交互

```mermaid
flowchart LR
  A["打开 App"] --> B["设备列表"]
  B -- "单击" --> C["设备卡（列表项高亮）"]
  B -- "双击（保留快捷）" --> D1["远程桌面会话"]
  C --> D1
  C --> D2["串流会话"]
  C --> D3["文件会话"]
  D1 -- "更多 > 切换到串流" --> D2
  D2 -- "工具栏 > 文件" --> D3
  D3 -- "返回" --> E["卡片顶部：恢复串流横幅"]
  E --> D2
```

| 形态 | 布局 |
|---|---|
| 手机（< 760） | 搜索/ID 输入 → 选中设备卡（紧凑，详情折叠）→ 设备列表；点选列表后自动滚动到卡片 |
| 平板（≥ 760） | 左：ID 输入 + 设备列表（flex 5）；右：设备卡（flex 6）。iPadOS 主从习惯 |
| 桌面（≥ 1180） | 右侧常驻 400 宽设备卡面板；< 1180 仍用对话框但不再套双层边框 |

---

## Global Constraints

- 基线分支：`prototype/matchdesk-brand`。**先确认 `feat/remote-privacy-screensaver-photo` 已合入主线**再开工；若未合入，Task 2 的 toolbar 修复步骤跳过并在 PR 中注明。
- 每个 Phase 一个分支一个 PR：Phase A＝Task 1–2（`design/tokens-l10n`）、Phase B＝Task 3–6（`design/device-workspace`）、Phase C＝Task 7（`design/desktop-panel`）、Phase D＝Task 8–9（`design/session-chrome`）、Phase E＝Task 10（`design/qa-gallery`）。每个 Task 一个提交，`git commit -s`。
- Flutter 命令统一用：`$F = 'D:\Projects\rustDesk\toolchain\flutter-git-3.24.5\bin\flutter.bat'`，在 `flutter\` 目录执行 `& $F test test\<file>.dart`。
- 保持 `useMaterial3: false`；**不新增 pub 依赖**。
- 所有可见文案走 `translate()` / `widget.translate()`；新 key 一律写入 `src/lang/cn.rs` 与 `src/lang/tw.rs`（UTF‑8 编辑，追加在 `].iter().cloned().collect();` 之前；已存在的 key 不重复添加）。
- 触控目标 ≥ 44×44 逻辑像素；文本对比度 ≥ 4.5:1；`textScaler` 2.0 下不得出现 overflow 异常。
- 不改持久化 key：`matchdesk-device-workspace`、`ipad-windows-pc-profile`；新增 JSON 字段全部可选、向后兼容。
- 提交前：`git diff --check`；`py -3 -B scripts/check-matchdesk.py`；相关 `flutter test`。

### 新增翻译 key（cn / tw）

| key | cn | tw |
|---|---|---|
| Remote desktop | 远程桌面 | 遠端桌面 |
| Full control and clipboard | 完整控制 · 剪贴板 | 完整控制 · 剪貼簿 |
| Stream | 串流 | 串流 |
| Low latency and gamepad | 低延迟 · 手柄 | 低延遲 · 手把 |
| Files | 文件 | 檔案 |
| Send and receive | 收发文件 | 收發檔案 |
| Stream address | 串流地址 | 串流位址 |
| Pair streaming | 串流配对 | 串流配對 |
| Device details | 设备详情 | 裝置詳情 |
| More actions | 更多操作 | 更多操作 |
| Add device | 添加设备 | 新增裝置 |
| Edit device | 编辑设备 | 編輯裝置 |
| Remove device | 移除设备 | 移除裝置 |
| Device name | 设备名称 | 裝置名稱 |
| Stream not set up | 未设置串流 | 尚未設定串流 |
| Set up streaming | 设置串流 | 設定串流 |
| Privacy required | 需防窥 | 需防窺 |
| Device is offline | 设备离线 | 裝置離線 |
| No devices yet | 还没有设备 | 尚無裝置 |
| Pick a device from the list | 从列表选择一台设备 | 從清單選擇一台裝置 |
| Switch to streaming | 切换到串流 | 切換到串流 |
| Start Privacy Screensaver | 启动隐私屏保 | 啟動隱私螢幕保護程式 |
| Back | 返回 | 返回 |
| Performance overlay | 性能浮层 | 效能浮層 |
| Touch layout | 触控布局 | 觸控配置 |
| Reset | 重置 | 重設 |
| Touch controls are hidden | 触控按键已隐藏 | 觸控按鍵已隱藏 |
| Host privacy confirmed | 主机已确认防窥 | 主機已確認防窺 |

## Review Focus

1. **列表里有、工作台里没有的设备**（或反之）：从列表选中必须新建 `host: ''` 的工作台条目，且**绝不覆盖**已有设备的串流地址/串流配置 → Task 3 `ensure` 测试 + Task 6 选择测试。
2. **375 宽手机 + 中文 + 2.0 字号**：模式块必须纵向堆叠且无 overflow → Task 4 布局测试。
3. **串流不可用**（无地址 / Tailscale 需登录 / 平台不支持）：模式块禁用且原因可见，绝不静默失效 → Task 4、Task 5 测试。
4. **旧数据**：单设备旧 JSON（`ipad-windows-pc-profile`）与现有多设备 JSON 原样可读，新字段缺省不报错 → Task 3 测试。
5. **"恢复串流"横幅只对对应设备出现**，切换到其他设备后不误显示 → Task 5 测试。

---

## File Structure

| 文件 | 职责 | Task |
|---|---|---|
| `flutter/lib/common/matchdesk_tokens.dart`（新） | 间距/圆角常量、`MdMode`、`MdModeColors` 主题扩展、模式/平台图标 | 1 |
| `flutter/lib/common.dart` | 注册 `MdModeColors`，补 textTheme 档位 | 1 |
| `scripts/check-matchdesk-l10n.py`（新）+ `scripts/test_check_matchdesk_l10n.py`（新） | CJK 字面量守卫 + 翻译 key 覆盖检查 | 2 |
| `src/lang/cn.rs`、`src/lang/tw.rs` | 新翻译 | 2 |
| `flutter/lib/common/matchdesk_device.dart`（新） | `MatchDeskDevice`、`MatchDeskWorkspace` 数据模型与编解码 | 3 |
| `flutter/lib/mobile/widgets/device_workspace/{mode_action_bar,device_header,status_chip}.dart`（新） | 设备卡展示组件 | 4 |
| `flutter/lib/mobile/widgets/windows_pc_profile_card.dart` | 重排为 头部→模式块→情境操作→详情折叠 | 3、5、6、9 |
| `flutter/lib/common/matchdesk_device_selection.dart`（新） | 列表↔设备卡的选择与跨页模式意图 | 6 |
| `flutter/lib/common/widgets/peer_card.dart` | 单击选中、选中高亮、副标题去重 | 6、7 |
| `flutter/lib/mobile/widgets/connection_workspace.dart`、`flutter/lib/mobile/pages/connection_page.dart` | 三槽位主从布局 | 6 |
| `flutter/lib/desktop/pages/connection_page.dart`、`desktop_home_page.dart` | 桌面右侧常驻面板、安装提示收敛 | 7 |
| `flutter/lib/common/widgets/toolbar.dart`、`flutter/lib/mobile/pages/remote_page.dart` | 切换到串流、会话栏图标 | 8 |
| `flutter/lib/common/matchdesk_streaming.dart`、`flutter/ios/Runner/MoonlightBridge.m`、`MoonlightEmbedded.patch` | 原生串流层文案下发与工具条自动隐藏 | 9 |
| `flutter/tool/design_gallery_test.dart`（新） | 本地设计走查截图（不进 CI） | 10 |

---

## Phase A — 设计地基

### Task 0: 准备分支与计划副本

- [x] **Step 1:** `git fetch build --prune`；确认 `git log build/prototype/matchdesk-brand --oneline | Select-String "privacy screensaver"` 有结果（即屏保分支已合入）。没有则记录"Task 2 Step 5 跳过"。
- [x] **Step 2:** `git switch -c design/tokens-l10n build/prototype/matchdesk-brand`
- [x] **Step 3:** 把本文件复制到 `docs/superpowers/plans/2026-12-05-matchdesk-design-upgrade.md`（去掉第 0.1 节图片引用），随 Task 1 一起提交。

Task 0 执行记录：远端基线为 29f629945，屏保分支尚未合入，Task 2 Step 5 按计划跳过。

### Task 1: 设计 token 与模式色

**Files:**
- Create: `flutter/lib/common/matchdesk_tokens.dart`
- Modify: `flutter/lib/common.dart:393-488`（`MyTheme._buildTheme`）
- Test: `flutter/test/matchdesk_tokens_test.dart`

**Interfaces — Produces:**
```dart
abstract final class MdSpace { static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32; }
abstract final class MdRadius { static const double sm = 8, md = 12, lg = 16, xl = 24; }
enum MdMode { desktop, stream, files }
typedef MdModePalette = ({Color fill, Color onFill, Color container, Color onContainer});
@immutable
class MdModeColors extends ThemeExtension<MdModeColors> {
  const MdModeColors({required this.desktop, required this.onDesktop, required this.desktopContainer, required this.onDesktopContainer,
    required this.stream, required this.onStream, required this.streamContainer, required this.onStreamContainer,
    required this.files, required this.onFiles, required this.filesContainer, required this.onFilesContainer,
    required this.success, required this.warning, required this.danger});
  static const light = MdModeColors(/* 见下表 */);
  static const dark = MdModeColors(/* 见下表 */);
  MdModePalette of(MdMode mode);
  static MdModeColors from(BuildContext context); // Theme.of(context).extension<MdModeColors>() ?? light
  // copyWith / lerp 按 ThemeExtension 规范实现
}
IconData mdModeIcon(MdMode mode); // desktop: Icons.desktop_windows_outlined, stream: Icons.sports_esports_outlined, files: Icons.folder_copy_outlined
IconData mdPlatformIcon(String platform); // 'Windows'→desktop_windows_outlined, 'Mac OS'→laptop_mac, 'Linux'→computer, 'Android'→phone_android, 'iOS'→phone_iphone, 其他→devices_other
```

**颜色值（已验算 WCAG 对比度均 ≥ 4.5）：**

| 角色 | light | dark |
|---|---|---|
| desktop / onDesktop | `0xFF2355D8` / `0xFFFFFFFF` | `0xFFA9C2FF` / `0xFF14284F` |
| desktopContainer / on | `0xFFE7EEFF` / `0xFF1D429F` | `0xFF253B6D` / `0xFFDCE7FF` |
| stream / onStream | `0xFF6D3FD6` / `0xFFFFFFFF` | `0xFFCDB8FF` / `0xFF2A1659` |
| streamContainer / on | `0xFFEFE8FF` / `0xFF4A23A8` | `0xFF3D2A6E` / `0xFFEDE3FF` |
| files / onFiles | `0xFF0F7B6C` / `0xFFFFFFFF` | `0xFF7FD8C6` / `0xFF07302A` |
| filesContainer / on | `0xFFDDF4EF` / `0xFF0B5A4F` | `0xFF14463F` / `0xFFCDF3EA` |
| success / warning / danger | `0xFF1B7F45` / `0xFF9A5B00` / `0xFFC62828` | `0xFF6FD39A` / `0xFFF2B65C` / `0xFFFF8A80` |

- [x] **Step 1: 写失败测试** `flutter/test/matchdesk_tokens_test.dart`
```dart
double contrast(Color a, Color b) {
  final l1 = a.computeLuminance(), l2 = b.computeLuminance();
  final hi = math.max(l1, l2), lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}
test('mode palettes meet WCAG AA in both themes', () {
  for (final c in [MdModeColors.light, MdModeColors.dark]) {
    for (final m in MdMode.values) {
      final p = c.of(m);
      expect(contrast(p.fill, p.onFill), greaterThanOrEqualTo(4.5));
      expect(contrast(p.container, p.onContainer), greaterThanOrEqualTo(4.5));
    }
  }
});
test('status colors are readable on the theme surface', () {
  for (final (theme, c) in [(MyTheme.lightTheme, MdModeColors.light), (MyTheme.darkTheme, MdModeColors.dark)]) {
    final surface = theme.colorScheme.surface;
    for (final s in [c.success, c.warning, c.danger]) {
      expect(contrast(s, surface), greaterThanOrEqualTo(4.5));
    }
  }
});
test('themes register MatchDesk mode colors', () {
  expect(MyTheme.lightTheme.extension<MdModeColors>(), MdModeColors.light);
  expect(MyTheme.darkTheme.extension<MdModeColors>(), MdModeColors.dark);
});
```
- [x] **Step 2:** `& $F test test\matchdesk_tokens_test.dart` → FAIL（`MdModeColors` 未定义）。
- [x] **Step 3:** 实现 `matchdesk_tokens.dart`；在 `_buildTheme` 的 `extensions` 列表追加 `darkMode ? MdModeColors.dark : MdModeColors.light`；`textTheme` 追加 `headlineSmall: 22/w700/onSurface`、`titleMedium: 16/w600/onSurface`、`labelMedium: 12/w600/onSurfaceVariant`。
- [x] **Step 4:** 测试 PASS；`& $F test test\windows_pc_profile_card_test.dart` 仍 PASS。
- [x] **Step 5:** `git add` 上述文件与计划副本 → `git commit -s -m "feat(design): add MatchDesk spacing, radius and mode color tokens"`

### Task 2: 文案守卫与术语统一

**Files:**
- Create: `scripts/check-matchdesk-l10n.py`、`scripts/test_check_matchdesk_l10n.py`
- Modify: `scripts/check-matchdesk.py`（`checks` 元组追加两项）、`src/lang/cn.rs`、`src/lang/tw.rs`、`flutter/lib/common/widgets/toolbar.dart:808-830`

**Interfaces — Produces（Python）：**
```python
CJK = re.compile(r"[\u3400-\u9fff]")
KEY_CALL = re.compile(r"\b(?:tr|translate|widget\.translate)\(\s*'([^'$\\]+)'\s*\)")
SCANNED_KEY_GLOBS = ["flutter/lib/mobile/widgets/windows_pc_profile_card.dart",
                     "flutter/lib/mobile/widgets/device_workspace/*.dart",
                     "flutter/lib/mobile/widgets/matchdesk_*.dart",
                     "flutter/lib/common/matchdesk_*.dart"]
REQUIRED_KEYS = [...]  # 「新增翻译 key」表第一列全部
def cjk_literal_lines(text: str) -> list[int]: ...   # 跳过以 // 开头的行，返回 1 起始行号
def lang_keys(rs_text: str) -> set[str]: ...          # 匹配 ^\s*\("(.+?)",
def missing_keys(keys: Iterable[str], rs_text: str) -> list[str]: ...
def main() -> int: ...  # flutter/lib/**/*.dart 任一 CJK 字面量 → 打印 path:line 返回 1；扫描到的 key ∪ REQUIRED_KEYS 在 cn.rs 或 tw.rs 缺失 → 打印并返回 1
```

- [x] **Step 1: 写失败测试** `scripts/test_check_matchdesk_l10n.py`（unittest，`importlib` 按文件路径加载 `check-matchdesk-l10n.py`）：
  - `cjk_literal_lines("// 注释\nText('启动')\n")` == `[2]`
  - `missing_keys(["Stream", "Files"], '        ("Stream", "串流"),\n')` == `["Files"]`
- [x] **Step 2:** `py -3 -B -m unittest scripts/test_check_matchdesk_l10n.py -v` → FAIL。
- [x] **Step 3:** 实现脚本；`check-matchdesk.py` 的 `checks` 追加 `("MatchDesk l10n unit", "-m", "unittest", "scripts/test_check_matchdesk_l10n.py", "-v")` 与 `("MatchDesk l10n", "scripts/check-matchdesk-l10n.py")`。
- [x] **Step 4:** `py -3 -B scripts/check-matchdesk-l10n.py` → 预期 FAIL，列出 `toolbar.dart:820` 与缺失 key。
- [ ] **Step 5（依赖屏保分支已合入）:** `toolbar.dart` 删除 `language/locale/inChinese/traditional` 四个局部变量，菜单项改为 `child: Text(translate('Start Privacy Screensaver'))`；`flutter/test/remote_privacy_screensaver_test.dart` 中对中文文本的断言改为对 `'Start Privacy Screensaver'`（测试环境 translate 回落为 key）。（当前基线分支未合入，按 Task 0 跳过。）
- [x] **Step 6:** 按「新增翻译 key」表写入 `cn.rs`、`tw.rs`；并把现有值改成用户语言：cn `("Sunshine address", "串流地址")`、`("Pair in Moonlight", "串流配对")`、`("Direct IP Access", "IP 直连")`；tw 同义改为 `串流位址`、`串流配對`、`IP 直連`。
- [x] **Step 7:** `py -3 -B scripts/check-matchdesk.py` → 全部 PASS；`& $F test test\remote_privacy_screensaver_test.dart` PASS。
- [x] **Step 8:** `git commit -s -m "chore(l10n): guard MatchDesk strings and use user-facing terms"` → 推送并开 PR（Phase A）。

---

## Phase B — 以设备为中心的工作台

> 新分支：`git switch -c design/device-workspace build/prototype/matchdesk-brand`（Phase A 合入后）。

### Task 3: 抽出设备数据模型（纯重构）

**Files:**
- Create: `flutter/lib/common/matchdesk_device.dart`
- Modify: `flutter/lib/mobile/widgets/windows_pc_profile_card.dart:54-98,180-233`（删除 `_WindowsPcProfile`，改用新模型）
- Test: `flutter/test/matchdesk_device_test.dart`

**Interfaces — Produces:**
```dart
class MatchDeskDevice {
  const MatchDeskDevice(this.peerId, this.host, {this.alias = '', this.platform = '', this.tailnetHost = '',
    this.useTailnet = false, this.streamProfile = const MatchDeskStreamProfile(), this.fileTargetConfirmation, this.lastMode});
  final String peerId, host, alias, platform, tailnetHost;
  final bool useTailnet;
  final MatchDeskStreamProfile streamProfile;
  final String? fileTargetConfirmation;
  final MdMode? lastMode;
  String get streamHost; // useTailnet ? tailnetHost : host
  String title(String Function(String) formatId); // alias 非空用 alias，否则 formatId(peerId)
  MdMode preferredMode({required bool streamingAvailable});
  MatchDeskDevice copyWith({String? host, String? alias, String? platform, String? tailnetHost, bool? useTailnet,
    MatchDeskStreamProfile? streamProfile, String? fileTargetConfirmation, MdMode? lastMode});
  static MatchDeskDevice? fromJson(Object? json);
  Map<String, Object> toJson(); // 新字段 'alias' / 'platform' / 'lastMode'(MdMode.name) 仅在非空时写出
}
class MatchDeskWorkspace {
  const MatchDeskWorkspace(this.devices, this.selectedId);
  final Map<String, MatchDeskDevice> devices; // 保持插入顺序
  final String? selectedId;
  MatchDeskDevice? get selected;
  static MatchDeskWorkspace decode(String raw); // 兼容：空串 / 单设备对象 / {'devices': [...], 'selectedId'}；非法 JSON → 空工作台
  String encode();  // 与现行 _saveDevices 完全一致：1 台→单对象；多台→{'devices','selectedId'}；0 台→{'devices': []}
  MatchDeskWorkspace upsert(MatchDeskDevice device, {bool select = true});
  MatchDeskWorkspace remove(String peerId); // 选中项被删时选第一台或 null
  MatchDeskWorkspace select(String peerId);
  MatchDeskWorkspace ensure(String peerId, {String alias = '', String platform = ''}); // 不存在→新增 host ''；存在→只补空的 alias/platform；并选中
}
MatchDeskDevice? matchDeskStreamTarget(String raw, String peerId); // 该 peer 存在且 streamHost 非空才返回
```
`preferredMode` 规则：`lastMode == stream` 但串流不可用或 `streamHost` 为空 → `desktop`；`lastMode` 为 null → 串流可用且有地址时 `stream`，否则 `desktop`；其余返回 `lastMode`。

- [x] **Step 1: 写失败测试** `matchdesk_device_test.dart`：
  - `decode('{"peerId":"legacy","host":"gaming-pc.local","tailnetHost":"100.64.0.1","streamProfile":{"fps":60}}')`：1 台，`selectedId == 'legacy'`，`streamProfile.fps == 60`
  - `decode('not json').devices` 为空
  - 新字段往返：`MatchDeskDevice('a','h',alias:'书房',platform:'Windows',lastMode:MdMode.files)` → `toJson()` → `fromJson` 后三个字段相等；`MatchDeskDevice('a','h').toJson()` 不含 `alias/platform/lastMode`
  - `ensure` 不覆盖：先 `upsert(MatchDeskDevice('a','pc.local', streamProfile: MatchDeskStreamProfile.game))`，再 `ensure('a', alias: 'PC')` → `host == 'pc.local'`、`streamProfile.fps == 120`、`alias == 'PC'`
  - `ensure('b', alias: 'Laptop')` → 新增 `host == ''`，`selectedId == 'b'`
  - `preferredMode`：`MatchDeskDevice('a','').preferredMode(streamingAvailable: true) == MdMode.desktop`；`MatchDeskDevice('a','h').preferredMode(streamingAvailable: true) == MdMode.stream`；`MatchDeskDevice('a','h', lastMode: MdMode.stream).preferredMode(streamingAvailable: false) == MdMode.desktop`
  - `encode` 空工作台 == `'{"devices":[]}'`
- [x] **Step 2:** 运行 → FAIL。
- [x] **Step 3:** 实现；卡片内部 `_devices/_selectedId` 改为持有一个 `MatchDeskWorkspace _workspace`，`_saveDevices` 改为 `_save(MatchDeskWorkspace next)`，写入 `next.encode()`。
- [x] **Step 4:** `& $F test test\matchdesk_device_test.dart test\windows_pc_profile_card_test.dart` → 全 PASS（**现有卡片测试不改一行**，证明纯重构）。
- [x] **Step 5:** `git commit -s -m "refactor(workspace): extract MatchDesk device model"`

### Task 4: 设备卡展示组件

**Files:**
- Create: `flutter/lib/mobile/widgets/device_workspace/mode_action_bar.dart`、`device_header.dart`、`status_chip.dart`
- Test: `flutter/test/device_workspace_widgets_test.dart`

**Interfaces — Produces:**
```dart
class ModeAction {
  const ModeAction({required this.mode, required this.title, required this.subtitle, this.onPressed, this.disabledReason});
  final MdMode mode; final String title, subtitle; final VoidCallback? onPressed; final String? disabledReason;
}
class ModeActionBar extends StatelessWidget {
  const ModeActionBar({super.key, required this.actions, required this.preferred});
  final List<ModeAction> actions; final MdMode preferred;
}
enum StatusTone { neutral, success, warning, info }
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.tone, this.icon});
  final String label; final StatusTone tone; final IconData? icon;
}
class DeviceHeader extends StatelessWidget {
  const DeviceHeader({super.key, required this.title, required this.subtitle, required this.platformIcon,
    this.chips = const [], this.trailing = const []});
  final String title, subtitle; final IconData platformIcon; final List<Widget> chips, trailing;
}
```

**视觉规格：**
- **ModeActionBar**：每块 `Key('md-mode-${mode.name}')`，`Material` + `InkWell`，最小高 76，内边距 `MdSpace.md`，圆角 `MdRadius.md`，块间距 `MdSpace.sm`。首选块：背景 `fill`、前景 `onFill`；其余：`container`/`onContainer`；禁用：`colorScheme.surfaceContainerHighest`/`onSurfaceVariant`。内容：图标 24（`mdModeIcon`）、标题 `titleMedium`、副标题 `bodySmall` 最多 2 行。宽度 `>= actions.length * textScaler.scale(128)` 时横排等宽；否则纵排，每块变为横向行（图标｜标题+副标题｜`Icons.chevron_right`）。**顺序永远按传入顺序，不因首选而重排。** 有 `disabledReason` 的禁用块，在条下方逐条显示 `Icons.info_outline`(16) + 原因文本，外包 `Semantics(liveRegion: true)`。每块 `Semantics(button: true, enabled: onPressed != null, label: '$title, $subtitle')`。
- **StatusChip**：体育场形（圆角 999），最小高 24，水平内边距 8，背景为语气色 12% 不透明度，前景为语气色；`icon` 为空时前置 8px 圆点。语气色：success→`success`，warning→`warning`，info→`desktop`，neutral→`onSurfaceVariant`。
- **DeviceHeader**：`Row[ 48×48 平台图标块（圆角 12，背景 desktopContainer，图标 24 onDesktopContainer），间距 12，Expanded(Column[ 标题 20/w700 最多 2 行省略，间距 2，副标题 bodySmall + FontFeature.tabularFigures()，有 chips 时间距 8 + Wrap(spacing 6, runSpacing 6) ]), ...trailing ]`。

- [x] **Step 1: 写失败测试**（`MaterialApp(theme: MyTheme.lightTheme, ...)`）：
  - `preferred tile uses the mode fill color`：preferred=stream，`md-mode-stream` 后代 `Material.color == MdModeColors.light.stream`；`md-mode-desktop` 为 `desktopContainer`
  - `disabled tile shows its reason`：stream `onPressed: null, disabledReason: 'Stream not set up'` → `find.text('Stream not set up')` 一个；其 `InkWell.onTap` 为 null；点 desktop 回调计数 1
  - `stacks on a narrow phone at 2x text`：`view.physicalSize = Size(375, 812)`、`MediaQuery(textScaler: TextScaler.linear(2))` → `tester.takeException()` 为 null，`getTopLeft(md-mode-stream).dy > getTopLeft(md-mode-desktop).dy`
  - `lays out in a row on tablets`：1024×768 → 三块 `dy` 相等
  - `tiles are at least 44 tall`：每块 `getSize().height >= 44`
- [x] **Step 2:** 运行 → FAIL。
- [x] **Step 3:** 实现三个组件（只依赖 `matchdesk_tokens.dart` 与 Material）。
- [x] **Step 4:** 运行 → PASS。
- [x] **Step 5:** `git commit -s -m "feat(workspace): add device header, status chips and mode action bar"`

### Task 5: 重排设备卡

**Files:**
- Modify: `flutter/lib/mobile/widgets/windows_pc_profile_card.dart:312-610,674-825`
- Test: `flutter/test/windows_pc_profile_card_test.dart`（更新查找器 + 新增用例）

**Interfaces:**
- Consumes：Task 3 `MatchDeskWorkspace/MatchDeskDevice`，Task 4 组件，Task 1 token。
- Produces（构造函数新增）：`this.framed = true`（false 时不包 Card，供桌面对话框用）、`this.peerSummary`（类型 `MatchDeskPeerSummary?`，Task 6 定义；本 Task 先在 `matchdesk_device_selection.dart` 里只放 typedef：`typedef MatchDeskPeerSummary = ({String id, String title, String platform, bool online});`）。

**自上而下的新结构：**
1. **恢复横幅**（`Key('md-resume-banner')`）：仅当 `_pendingResume?.route == _streamRoute(selected)`。背景 `streamContainer`，`Icons.play_circle_outline` + 文本 `Resume stream` + 右侧 `FilledButton`（`Resume stream`，背景 `stream`）。
2. **DeviceHeader**：`title = device.title(formatID)`；`subtitle = alias 非空 ? formatID(peerId) : streamHost`；`platformIcon = mdPlatformIcon(device.platform)`。chips：`peerSummary` 存在时显示 `Online`(success)/`Offline`(neutral)；串流可用且 `streamHost` 为空时显示 `Stream not set up`(warning)；`streamProfile.requirePrivacy` 时显示 `Privacy required`(info, `Icons.lock_outline`)。trailing：支持串流设置时 `IconButton(tooltip: 'Streaming settings', Icons.tune)`；`PopupMenuButton(tooltip: 'More actions', Icons.more_horiz)`，菜单项依次：`Add device`、`Edit device`、（`canPairHost && host 非空`）`Pair streaming`、（有 `connectTerminal`）`Terminal (beta)`、`PopupMenuDivider`、`Remove device`（文字色 `danger`）。
3. **ModeActionBar**：`desktop`（`Remote desktop` / `Full control and clipboard`）；`streamingAvailable` 时加 `stream`（`Stream` / `Low latency and gamepad`；`streamHost` 为空 → `disabledReason: tr('Stream not set up')`；嵌入 Tailscale 不可开 → `disabledReason` 用现有 Tailscale 状态文案）；有 `connectFiles` 时加 `files`（`Files` / `Send and receive`）。`preferred = device.preferredMode(streamingAvailable: widget.streamingAvailable)`。**按下任一模式：先 `_save(_workspace.upsert(device.copyWith(lastMode: mode)))`，再执行原有动作。**
4. **情境操作**：`streamHost` 为空且串流可用 → `TextButton.icon(Icons.add_link, 'Set up streaming')` 打开编辑对话框；`peerSummary?.online == false` 且有 `buildWakeAction` → 一行 `StatusChip('Device is offline', neutral)` + 唤醒组件；现有 Tailscale 控件与 Android 提示保持原逻辑。
5. **设备详情**：`ExpansionTile(key: Key('md-device-details'), title: 'Device details', initiallyExpanded: false)`，内含原 endpoints 块（标签 `Stream address` 替换 `Sunshine address`）；设备在线或状态未知时唤醒组件也放这里。
6. **空状态**（无设备）：`Icons.devices_other`(40, onSurfaceVariant) + `No devices yet`(titleMedium) + `Pick a device from the list`(bodySmall) + `FilledButton.icon(Icons.add, 'Add device')`。
7. 编辑对话框顶部新增可选字段 `Device name`（`maxLength: 40`）写入 `alias`；`Sunshine address` 字段标签改为 `Stream address`。
8. 本 Task 暂时保留设备下拉框（Task 6 删除）。

- [x] **Step 1: 更新现有测试**：`'Open desktop'`→`'Remote desktop'`，`'Game streaming'`→`'Stream'`，`'Transfer file'`→`'Files'`；`find.byTooltip('Add')` → 先点 `find.byTooltip('More actions')` 再点 `find.text('Add device')`；`find.byTooltip('Remove')` → 菜单 `Remove device`；串流按钮可用性改为 `tester.widget<InkWell>(find.descendant(of: find.byKey(const Key('md-mode-stream')), matching: find.byType(InkWell))).onTap`。
- [x] **Step 2: 新增失败测试**：
  - `remembers the last mode per device`：点 `md-mode-files` → `jsonDecode(saved!)['lastMode'] == 'files'`（单设备形态）；重新 mount 后 `md-mode-files` 的 `Material.color == MdModeColors.light.files`
  - `header shows the device alias`：初始 `{"peerId":"123456789","host":"pc.local","alias":"书房 PC"}` → `find.text('书房 PC')` 一个、`find.text('Remote Computer')` 无
  - `privacy chip follows the stream profile`：`streamProfile: {"requirePrivacy": true}` → `find.text('Privacy required')` 一个
  - `stream disabled without an address explains why`：`host: ''` → `find.text('Stream not set up')` 至少一个，且 `find.text('Set up streaming')` 一个
  - `resume banner only shows for its device`：沿用现有恢复测试的通道 mock，触发待恢复后切到另一台设备 → `find.byKey(const Key('md-resume-banner'))` 无；切回 → 一个
  - `details are collapsed by default`：`find.text('pc.local')` 在点开 `md-device-details` 前无、点开后一个
- [x] **Step 3:** 运行 → 新用例 FAIL。
- [x] **Step 4:** 实现。
- [x] **Step 5:** `& $F test test\windows_pc_profile_card_test.dart test\device_workspace_widgets_test.dart` → PASS；`py -3 -B scripts/check-matchdesk.py` PASS。
- [x] **Step 6:** `git commit -s -m "feat(workspace): device-first card with remembered mode and progressive actions"`

### Task 6: 列表即选择器 + 主从布局

**Files:**
- Modify/Create: `flutter/lib/common/matchdesk_device_selection.dart`
- Modify: `flutter/lib/common/widgets/peer_card.dart:62-95`、`flutter/lib/mobile/widgets/windows_pc_profile_card.dart`（监听选择、删除下拉框）、`flutter/lib/mobile/widgets/connection_workspace.dart`、`flutter/lib/mobile/pages/connection_page.dart:89-138`
- Test: `flutter/test/matchdesk_device_selection_test.dart`（新）、`flutter/test/connection_workspace_test.dart`（改）

**Interfaces — Produces:**
```dart
typedef MatchDeskPeerSummary = ({String id, String title, String platform, bool online});
typedef MatchDeskModeIntent = ({String id, MdMode mode});
abstract final class MatchDeskDeviceSelection {
  static final selected = ValueNotifier<MatchDeskPeerSummary?>(null);
  static final intent = ValueNotifier<MatchDeskModeIntent?>(null); // Task 8 使用
  static int _mounted = 0;
  static bool get workspaceMounted => _mounted > 0;
  static void attach();  // _mounted++
  static void detach();  // _mounted--
  static MatchDeskPeerSummary summarize(Peer peer); // title: alias → hostname → formatID(id)
}
class ConnectionWorkspace extends StatefulWidget {
  const ConnectionWorkspace({super.key, required this.idField, required this.detail, required this.peers});
}
```
`WindowsPcProfileCard` 新参数 `this.registerForSelection = false`：为 true 时 `initState` 调 `attach()` 并监听 `selected`，`dispose` 调 `detach()`。

**行为规格：**
- `peer_card.dart` 的 `onTap`（非多选）：`MatchDeskDeviceSelection.workspaceMounted` 为真 → `selected.value = summarize(peer)`（移动端与桌面端都如此）；否则保持原逻辑（移动端连接、桌面端 `peerTabModel.select`）。**双击仍直接打开远程桌面。**
- 选中高亮：竖屏 `Card` 与横屏装饰外包 `ValueListenableBuilder(selected)`，`selected?.id == peer.id` 时边框 `BorderSide(colorScheme.primary, width: 2)`，否则保持现状。
- 卡片收到选择：`_save(_workspace.ensure(s.id, alias: s.title, platform: s.platform))` 并把 `s` 存为当前 `peerSummary`；删除 `Key('matchdesk-selected-device')` 下拉框。
- `ConnectionWorkspace`：宽（≥ 760）→ `Row[ Expanded(flex 5, Column[idField, gap 12, Expanded(带边框面板(peers))]), gap 24, Expanded(flex 6, SingleChildScrollView(detail)) ]`；窄 → `CustomScrollView[ idField, detail（带 GlobalKey）, SliverFillRemaining(peers) ]`，`selected` 变化时 `Scrollable.ensureVisible(detailKey.currentContext!, duration: 250ms, curve: Curves.easeOutCubic)`。
- `mobile/pages/connection_page.dart`：`idField: _buildRemoteIDTextField()`（更新提示置于其上），`detail: _buildWindowsPcProfile()`，卡片传 `registerForSelection: true`。

- [x] **Step 1: 写失败测试** `matchdesk_device_selection_test.dart`（iOS variant，复用现有卡片测试的 mount 方式）：
  - `selecting an unknown peer adds it without a stream host`：初始 `{"peerId":"a","host":"pc.local"}`；`selected.value = (id: 'b', title: 'Laptop', platform: 'Mac OS', online: true)` + `pumpAndSettle` → saved 含 `{'peerId':'b','host':'','alias':'Laptop','platform':'Mac OS'}`、`selectedId == 'b'`，标题显示 `Laptop`、chip 显示 `Online`
  - `selecting a known peer keeps its stream settings`：再选 `a` → saved 中 `a.host == 'pc.local'`、`selectedId == 'a'`
  - `attach and detach track mounting`：mount 后 `workspaceMounted` 为 true，`pumpWidget(SizedBox())` 后为 false
- [x] **Step 2: 改** `connection_workspace_test.dart`：1024×768 下 `getTopLeft(peer).dx < getTopLeft(detail).dx` 且 `getTopLeft(idField).dy < getTopLeft(peer).dy`；390×844 下 `idField.dy < detail.dy < peer.dy`；三次尺寸切换后输入文本仍在、`takeException()` 为 null。
- [x] **Step 3:** 运行 → FAIL。
- [x] **Step 4:** 实现。
- [x] **Step 5:** `& $F test test\matchdesk_device_selection_test.dart test\connection_workspace_test.dart test\windows_pc_profile_card_test.dart test\peer_card_menu_semantics_test.dart` → PASS。
- [x] **Step 6:** `git commit -s -m "feat(workspace): select devices from the list in a master-detail layout"` → 推送并开 PR（Phase B），附 Task 10 的走查截图。

---

## Phase C — 桌面端

### Task 7: 桌面常驻设备面板与网格去重

**Files:**
- Modify: `flutter/lib/desktop/pages/connection_page.dart:399-433,700-760`、`flutter/lib/common/widgets/peer_card.dart:137-140,201,389`、`flutter/lib/desktop/pages/desktop_home_page.dart:594-`（`buildInstallCard`）
- Test: `flutter/test/desktop_connection_panel_test.dart`

**规格：**
- 连接页宽度 ≥ 1180：右侧常驻宽 400 的 `WindowsPcProfileCard(framed: true, registerForSelection: true, …)`，头部 `Remote Computer` 按钮隐藏；< 1180：保持按钮 + `DesktopDeviceWorkspaceDialog`，对话框内卡片传 `framed: false`（去掉双层边框）。内嵌模式下 `connectDesktop/Files/Terminal` 不再 `Navigator.pop`。
- `peer_card.dart`：把底部标题 `peer.alias.isEmpty ? formatID(peer.id) : peer.alias` 抽成 `String _peerTitle(Peer peer)` 并在 `:201`、`:389` 复用；`_peerSubtitle` 在 `hostname.isEmpty || hostname == _peerTitle(peer)` 时只返回状态。
- `buildInstallCard`：改为单行紧凑提示：圆角 `MdRadius.md`，背景 `warning` 10%，前置 `Icons.warning_amber_rounded`(18, warning)，正文 `maxLines: 2` 省略并用 `Tooltip` 显示全文，按钮改 `TextButton`。

- [x] **Step 1: 写失败测试**（`desktop_connection_panel_test.dart` 追加）：
  - `wide desktop shows the device panel inline`：1440×900 → `find.byType(WindowsPcProfileCard)` 一个，`find.text('Remote Computer')` 无
  - `narrow desktop keeps the dialog without a nested frame`：1000×700 → 点 `Remote Computer` → 对话框内 `WindowsPcProfileCard.framed == false`
  - `grid subtitle drops a duplicated hostname`：构造 `Peer(alias: '', hostname: 'Studio PC', id: 'Studio PC')` 这类标题等于主机名的用例 → 副标题为 `'Online'`（如构造 Peer 成本高，把 `_peerSubtitle` 提成顶层 `@visibleForTesting String peerCardSubtitle(String status, String hostname, String title)` 测纯函数）
- [x] **Step 2:** 运行 → FAIL；**Step 3:** 实现；**Step 4:** 运行 → PASS。
- [x] **Step 5:** `git commit -s -m "feat(desktop): dock the device workspace and tidy peer cards"` → PR（Phase C）。

---

## Phase D — 会话层

### Task 8: 桌控 → 串流一键切换 + 会话栏图标

**Files:**
- Modify: `flutter/lib/common/widgets/toolbar.dart`（`toolbarControls`）、`flutter/lib/mobile/pages/remote_page.dart:621-716`、`flutter/lib/mobile/widgets/windows_pc_profile_card.dart`（监听 `intent`）
- Test: `flutter/test/matchdesk_device_selection_test.dart`（追加）

**规格：**
- `toolbarControls` 在 `isMobile && MatchDeskDeviceSelection.workspaceMounted && matchDeskStreamTarget(raw, id) != null` 时追加 `TTextMenu(child: Text(translate('Switch to streaming')), onPressed: …)`；`raw` = `bind.getLocalFlutterOption(k: WindowsPcProfileCard.profileOptionKey)`，为空时读 legacy key。`onPressed`：`MatchDeskDeviceSelection.intent.value = (id: id, mode: MdMode.stream); closeConnection(id: id);`
- 卡片监听 `intent`：值的 `id` 在工作台中 → `select(id)` 后在下一帧（`WidgetsBinding.instance.addPostFrameCallback`）调用现有 `_openGame(device)`，随后把 `intent.value = null`。复用 `_openGame` 的全部校验（Tailscale、地址、防窥）。
- `remote_page.dart` 底栏：`Icons.clear` → `Icons.close`，颜色 `MdModeColors.from(context).danger`；`Icons.tv` → `Icons.display_settings_outlined`；`Icons.build` → `Icons.bolt_outlined`。tooltip 不变。

- [x] **Step 1: 写失败测试** `intent opens the stream for the selected device`：mock `rustdesk/moonlight` 通道记录 `open` 调用；mount 卡片（`{"peerId":"a","host":"pc.local"}`、`streamingAvailable: true`）；`intent.value = (id: 'a', mode: MdMode.stream)` + `pumpAndSettle` → 通道收到一次 `open` 且 `arguments['host'] == 'pc.local'`，`intent.value` 为 null。
- [x] **Step 2:** 运行 → FAIL；**Step 3:** 实现；**Step 4:** 运行 → PASS，并跑 `test\request_approval_menu_test.dart test\popup_menu_hover_test.dart` 确认菜单未回归。
- [x] **Step 5:** `git commit -s -m "feat(session): switch a desktop session to streaming in one step"`

### Task 9: iPad 原生串流层本地化与自动隐藏

**Files:**
- Modify: `flutter/lib/common/matchdesk_streaming.dart:61-86`、`flutter/lib/mobile/widgets/windows_pc_profile_card.dart`（`_openGame` 传 labels）、`flutter/ios/Runner/MoonlightBridge.m`（`open` 处理）、`flutter/ios/Runner/MoonlightEmbedded.patch`、`scripts/check-matchdesk.py`
- Test: `flutter/test/matchdesk_streaming_test.dart`

**Interfaces:**
- `MatchDeskStreaming.open({…, Map<String, String> labels = const {}})`：仅嵌入路径且非空时在参数中加入 `'labels': labels`。
- 卡片传入：`{'back': tr('Back'), 'performanceOverlay': tr('Performance overlay'), 'touchLayout': tr('Touch layout'), 'cancel': tr('Cancel'), 'reset': tr('Reset'), 'save': tr('Save'), 'ok': tr('OK'), 'touchControlsHidden': tr('Touch controls are hidden'), 'privacyConfirmed': tr('Host privacy confirmed')}`。
- 原生：`MoonlightBridge.m` 在 `open` 中：`labels` 为 `NSDictionary` 且键值都是 `NSString` → `[NSUserDefaults.standardUserDefaults setObject:labels forKey:@"MatchDeskStreamLabels"]`，否则 `removeObjectForKey:`。
- 补丁内新增**仅头文件** `Limelight/Stream/MatchDeskLabels.h`：
```objc
static inline NSString *MatchDeskLabel(NSString *key, NSString *fallback) {
    NSDictionary *labels = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"MatchDeskStreamLabels"];
    NSString *value = labels[key];
    return [value isKindOfClass:NSString.class] && value.length > 0 ? value : fallback;
}
```
- 补丁内替换：`@"Back to MatchDesk"`→`MatchDeskLabel(@"back", @"Back")`；`@"Performance overlay"`、`@"Touch layout"`、`@"Cancel"`、`@"Reset"`、`@"Save"`、`@"OK"`、`@"Touch controls are hidden"`、`@"Host privacy confirmed at stream start"` 同理（键见上）。
- 工具条视觉：返回按钮 `systemImageNamed:@"chevron.backward"` + 文本 `MatchDeskLabel(@"back", …)`；两个按钮放进 `UIVisualEffectView`（`UIBlurEffectStyleSystemUltraThinMaterialDark`），胶囊圆角 18、高 36、水平内边距 12。**自动淡出**：最后一次交互 4 秒后 alpha 动画到 0.25 并把按钮 `userInteractionEnabled = NO`；胶囊上的 `UITapGestureRecognizer` 在淡出态消费点击→恢复 alpha 1 与可交互并重新计时；`UIAccessibilityIsVoiceOverRunning()` 为真时不淡出。

**补丁编辑流程（Windows 上执行，注意不要用 PowerShell `>` 重定向，会写成 UTF‑16）：**
```powershell
$repo = (git rev-parse --show-toplevel); $v = "$env:TEMP\ml-vendor"
git clone --filter=blob:none https://github.com/moonlight-stream/moonlight-ios.git $v
git -C $v checkout --detach 02dc9780496eeeac6d01c8bbdccb8b6fe71ef28a
git -C $v apply --whitespace=nowarn "$repo\flutter\ios\Runner\MoonlightEmbedded.patch"
# …编辑 $v 下文件，新增 Limelight/Stream/MatchDeskLabels.h…
git -C $v add -A
git -C $v diff --cached --binary --output="$repo\flutter\ios\Runner\MoonlightEmbedded.patch"
# 自检：在全新克隆上 git apply --check 通过
```

- [x] **Step 1: 写失败测试**（`matchdesk_streaming_test.dart`）`open forwards localized stream labels`：iOS variant，mock 通道捕获参数，调用 `open(host: 'pc.local', labels: {'back': '返回'})` → `arguments['labels'] == {'back': '返回'}`；`labels` 为空时参数不含 `'labels'` 键。
- [x] **Step 2:** `check-matchdesk.py` 追加静态检查：补丁中以 `+` 开头（排除 `+++`）的行若匹配 `(setTitle:|actionWithTitle:|alertControllerWithTitle:|title\.text = )@"` 则失败并打印行；`MoonlightEmbedded.patch` 必须包含 `MatchDeskLabels.h`。
- [x] **Step 3:** 运行两者 → FAIL；**Step 4:** 实现 Dart、`MoonlightBridge.m`、补丁；**Step 5:** 运行 → PASS。
- [ ] **Step 6:** 推送后触发 IPA 构建验证编译：`gh workflow run ipad-prototype.yml -R Maximora-byte/matchdesk --ref design/session-chrome`；`gh run watch -R Maximora-byte/matchdesk` → success。
- [ ] **Step 7:** `git commit -s -m "feat(iOS): localize the stream overlay and fade it when idle"` → PR（Phase D）。

---

## Phase E — 设计走查

### Task 10: 设计走查截图工具与验收清单

**Files:**
- Create: `flutter/tool/design_gallery_test.dart`（放在 `tool/`，CI 的 `flutter test` 不会执行）
- Modify: `.gitignore`（追加 `flutter/tool/gallery/`）

**规格：**
- 渲染矩阵：`{phone 390×844, tablet 1180×820, desktop 1440×900} × {light, dark} × {en, zh} × {textScale 1.0, 2.0}`，内容为 `ConnectionWorkspace(idField, WindowsPcProfileCard(假数据：书房 PC / 办公笔记本，一台有串流地址 + requirePrivacy，一台无地址), peers: 两项假列表)`；`zh` 使用测试内联 `Map<String,String>`（取「新增翻译 key」表 + 卡片已用 key）作为 `translate`。
- 字体：从 `$env:FLUTTER_ROOT\bin\cache\artifacts\material_fonts\` 载入 `Roboto-Regular.ttf` 与 `MaterialIcons-Regular.otf`；CJK 字体路径取环境变量 `MD_GALLERY_CJK_FONT`，缺省 `C:\Windows\Fonts\simhei.ttf`，用 `FontLoader` 注册为同一 family 的 fallback。
- 输出：`await expectLater(find.byType(MaterialApp), matchesGoldenFile('gallery/<device>-<theme>-<locale>-<scale>.png'))`，运行：`& $F test tool\design_gallery_test.dart --update-goldens`，再把 `flutter\tool\gallery\*.png` 复制到 `D:\Projects\rustDesk\reports\design-upgrade\` 供评审。

**设计验收清单（每个 Phase 的 PR 描述都要附上勾选结果）：**

| 检查项 | 通过标准 |
|---|---|
| 层级 | 每屏只有 1 个实心主操作（首选模式块）；ID/地址默认不可见 |
| 一致性 | 新代码无 `Colors.*` 直写颜色、无未登记圆角（只用 `MdRadius`）与间距（只用 `MdSpace`） |
| 可达性 | 触控目标 ≥ 44；对比度测试通过；2.0 字号截图无截断、无 overflow |
| 文案 | `check-matchdesk-l10n.py` 通过；中英截图无混排 |
| 操作 | 手机：点列表→卡片自动滚入视野；平板：列表左、卡片右；桌面 ≥ 1180 常驻面板 |
| 记忆 | 同一设备第二次打开时首选模式＝上次使用模式 |
| 会话 | 桌控"更多"里有"切换到串流"；iPad 串流工具条 4 秒后淡出、点一下恢复、中文显示 |

- [x] **Step 1:** 实现 gallery 测试；**Step 2:** 生成截图并逐项对照清单；**Step 3:** 全量回归 `& $F test`（在 `flutter\`）与 `py -3 -B scripts/check-matchdesk.py`；**Step 4:** `git commit -s -m "test(design): add a local design review gallery"` → PR（Phase E）。
- 本地生成并像素复验 24 张截图。Windows 全量回归 259 通过、1 跳过，已有的 download_path_test.dart 符号链接用例因 errno 1314 失败。iPad 交互留待真机验收。

---

## 风险与回滚

- **行为变化**：移动端"单击 = 连接"改为"单击 = 选中"（双击仍连接）。若真机反馈不适应，回滚 Task 6 中 `peer_card.dart` 的 `onTap` 分支即可，其余改动独立。
- **补丁漂移**：Task 9 只改补丁内已有的 MatchDesk 段落与新增头文件；IPA CI 构建是唯一编译验证，失败则不合并 Phase D。
- **旧数据**：Task 3 的编码与现行完全一致，回滚任何后续 Task 都不会损坏用户已保存的工作台。
