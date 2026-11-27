# Ejector

> macOS 菜单栏小工具：推出外置磁盘被拒绝时，告诉你**到底是哪个进程**在占用，并允许你结束它。

[English](README.md) · [下载](../../releases/latest) · [工作方式](#工作方式)

![Ejector 预览](docs/screenshots/hero-zh.png)

![macOS](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6.4-orange)
![Size](https://img.shields.io/badge/App-%3C1%20MB-success)
![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)
![Tests](https://img.shields.io/badge/tests-30%20passing-success)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

## 为什么

macOS 的"无法推出磁盘"弹窗只告诉你"有程序在用"，然后给你两个选择：取消，或者强制推出——**它既不说是谁，也不让你先关掉那个程序**。强制推出有丢数据的风险；取消又只能自己去活动监视器里翻。

Ejector 把中间缺的那一步补上：

- 显示占用者的名称、PID、用户、原因（读 / 写 / 工作目录 / 向系统声明占用）、涉及的文件路径；
- 允许你逐个结束进程，或一次结束全部；
- **一键修复**：自动循环「结束占用者 → 重试卸载」，直到卷真的被推出；
- 结束后自动重查，确认卷真的卸载了才提示"可以拔出"；
- root 进程（`mds`、`fseventsd`、`backupd` 等）也能识别并结束，需要时弹一次管理员授权。

## 截图

![Ejector 在 macOS 上运行](docs/screenshots/screen-zh.png)

| 占用窗口 | 菜单栏 |
| --- | --- |
| ![窗口](docs/screenshots/window-zh.png) | ![菜单栏](docs/screenshots/menu-bar.png) |

界面支持简体中文与英文，默认跟随系统语言，可用 `--lang zh|en` 强制指定。
截图是真实运行的捕获（示例诊断数据），不是拼贴的假图。

Ejector 是菜单栏 App：常驻在右上角 ⏏。如果想在 Dock 里看到它，菜单里勾选
**在 Dock 中显示图标**；**开机启动**也在同一个菜单里（之后可在 系统设置 → 通用 → 登录项 管理）。

## 安装

### 下载 `.dmg`

从 [Releases](../../releases/latest) 下载最新的 `Ejector-<version>.dmg`，打开后把 **Ejector** 拖进*应用程序*。
然后到*应用程序*文件夹双击 **Ejector**：它有自己的图标，启动后菜单栏出现 ⏏；默认不占用 Dock。

> 当前是 **ad-hoc 签名、未公证**（还没有 Apple Developer ID）。首次打开可能被 Gatekeeper 拦：右键 → **打开**，或运行
> `xattr -dr com.apple.quarantine /Applications/Ejector.app`。

### 从源码构建

要求：macOS 14+、Command Line Tools（`xcode-select --install`）。不需要 Xcode、Homebrew、Node 或任何运行时。

```bash
git clone <repo> && cd ejector
bash scripts/build-app.sh      # 构建 release 并打包 dist/Ejector.app
open dist/Ejector.app          # 菜单栏出现 ⏏
```

也可以自己打 DMG：

```bash
bash scripts/build-dmg.sh      # → dist/Ejector-<version>.dmg
```

**卸载** = 菜单栏"退出 Ejector"，若开过"开机启动"先关掉，再删除 App。没有安装器、后台 helper、内核扩展。

## 工作方式

Ejector 不猜测、不扫全盘，而是**先让系统自己说出元凶**，再据此定向检查。

```
点击「查清占用并推出…」
        │
        ▼
 getmntinfo 列出可推出的卷 ──► diskutil unmount <mount>
                                      │ 被拒绝
                                      ▼
                     解析 stderr：dissented by PID 1234 (/path)
                                      │
              ┌───────────────────────┴───────────────────────┐
              ▼                                               ▼
   lsof -n -P -F pcuftan -- <mount>                 ps / proc_pidpath
   （只扫这个挂载点）                                （名字、路径、用户）
              └───────────────────────┬───────────────────────┘
                                      ▼
                     合并去重 → 占用者列表（原因 / root / 写入中 / 系统服务）
                                      │
                                      ▼
              SIGTERM → 等 2 秒 → SIGKILL（EPERM 则 osascript 授权批量结束）
                                      │
                                      ▼
                     getmntinfo 复查：卷还在？
                        ├─ 在 → 回到 diskutil 重试（每轮只报一个 dissenter）
                        └─ 不在 → 已卸载，可以拔出
```

几个关键设计（都来自真机实测，细节见 [`docs/adr/0001-architecture.md`](docs/adr/0001-architecture.md)）：

1. **Disk Arbitration 指认是权威信息源**：`diskutil unmount` 失败时会打印 `dissented by PID <pid> (<path>)`，连 root 进程都能点名——系统 GUI 不显示这个。
2. **必须循环**：每次卸载尝试只报**一个** dissenter；两个进程占用时，得"卸载 → 解析 → 结束 → 重试"最多 5 轮。
3. **不信退出码，信挂载表**：实测 `diskutil` 会返回失败但卷其实已卸载；所以成功与否一律以 `getmntinfo` 的实际挂载状态为准。
4. **`lsof` 必须限定挂载点**：裸跑会挂死 60 秒以上；限定后毫秒级。非 root 只能看到同用户进程，root 占用者靠 DA 指认 + 管理员结束。

## 权限与安全

- **平时零特权**：诊断只用当前用户权限的 `diskutil` / `lsof` / `ps`，不安装常驻 helper。
- **只有结束 root 进程时**才弹一次管理员密码，结束完即止。
- **只读路径，不读内容**：展示文件路径与进程元数据，不读取、不缓存文件内容。
- **无网络**：代码里没有任何网络请求。
- 结束进程是破坏性操作，可能丢失未保存数据；界面按进程逐个确认，系统守护进程（`mds` 等）二次确认，且可能被 launchd 立刻拉起——这是系统行为。

## 命令行

```bash
.build/debug/ejectorctl list                              # 可推出的外部卷
.build/debug/ejectorctl holders  "/Volumes/Samsung T7"    # 谁打开了文件（不尝试卸载）
.build/debug/ejectorctl diagnose "/Volumes/Samsung T7"    # 试卸载 + 诊断（会真的尝试卸载）
.build/debug/ejectorctl unmount  "/Volumes/Samsung T7" --kill --force
```

退出码：`0` 成功、`2` 被进程阻止、`3` 参数错误、`4` 需要管理员权限或卷不存在、`5` 执行失败。

## 已知限制

- 看不到内核级占用（如文件系统本身损坏）；这类情况会明确提示"没有找到可见进程"，而不是假装成功。
- 暂未实现：Spotlight 索引排除助手、卡死卷的自动强制卸载、App Store 分发。
- 结束进程可能丢数据，见上。
- 非 root 的 `lsof` 只列当前用户能看到的进程；root 占用者靠 DA 指认 + 管理员结束。
- 未做：开机自启、Spotlight 索引排除、自动接管系统卸载失败、强制卸载（见 `tasks/BACKLOG.md`）。

## 验证

```bash
bash scripts/verify.sh
```

包含：构建 → 30 个 Swift Testing 单元测试 → 真实 APFS 磁盘映像 + 真实占用进程的端到端验证 → App 打包 → CLI 冒烟。e2e 只碰临时磁盘映像，不碰真实磁盘。

没有 Xcode/预览时可以离线检查界面：

```bash
swift build
./.build/debug/Ejector --demo-window --lang zh                # 用示例数据在桌面上显示占用窗口
./.build/debug/Ejector --snapshot --lang zh /tmp/win.png     # 离屏渲染占用窗口
./.build/debug/Ejector --popup-menu                          # 直接弹出状态栏菜单，便于截图检查
```

## 项目结构

```
Sources/EjectorCore/      纯逻辑内核（可测、无 UI）
  MountTable.swift        getmntinfo 挂载表
  CommandRunner.swift     带超时的进程执行
  Dissenter.swift         解析 diskutil 的 DA 指认
  Lsof.swift              限定挂载点的 lsof 解析
  ProcessInspector.swift  ps / proc_pidpath / kill(pid,0)
  ProcessTerminator.swift 普通结束 + osascript 提权
  Blocker.swift           合并"系统指认"与"打开文件"为占用者
  EjectorEngine.swift     诊断与卸载编排
  Repair.swift            一键修复循环（结束 → 重试）
  L10n.swift              中英文文案
Sources/EjectorCLI/       ejectorctl
Sources/Ejector/          AppKit 菜单栏 App（LoginItem.swift 封装 SMAppService）
Assets/AppIcon.icns       App 图标（重建：bash scripts/make-icon.sh）
Tests/EjectorCoreTests/   Swift Testing 单元测试
scripts/verify.sh         全量验证入口
scripts/make-icon.sh      重新生成 App 图标
scripts/make-hero.sh      重新生成 README 头图
docs/adr/                 技术取舍
```

## Roadmap

- [x] 开机自启（`SMAppService.mainApp`，菜单开关）
- [x] 一键修复：自动循环结束占用者直到卸载成功
- [x] 中英双语界面 + 对应语言截图
- [ ] Spotlight 索引排除引导（`mdutil -i off`，需管理员）
- [ ] Developer ID 签名 + 公证，下载后无需 Gatekeeper 绕行

## License

[MIT](LICENSE) © 2026 Zihan Wang
