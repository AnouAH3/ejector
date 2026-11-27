# AGENTS.md

> 放在仓库**根目录**。任何 AI 编码代理（以及人）动手前必须先读完这份文件。
> 冲突时的优先级：本文件 > 任务契约 > 代理的默认习惯。

## 1. 项目速览

| 项 | 值 |
|---|---|
| 技术栈 | Swift 6.4（Command Line Tools）+ SwiftPM（tools 5.9）+ AppKit |
| 目标系统 | macOS 14+（开发机 macOS 27.2.1 arm64） |
| 包管理器 | 无；Swift Package Manager 随 CLT 提供 |
| 运行入口 | `Sources/Ejector/main.swift`（菜单栏 App）、`Sources/EjectorCLI/main.swift`（`ejectorctl`） |
| 测试框架 | Swift Testing（`import Testing`；XCTest 在 CLT 下不可用） |
| 代码风格 | `swift-format` 未安装；跟随现有文件风格，4 空格缩进 |

## 2. 命令（唯一事实来源）

| 用途 | 命令 |
|---|---|
| 构建 | `swift build` |
| 单元测试 | `swift test` |
| 端到端（真实 APFS 磁盘映像） | `bash scripts/e2e.sh` |
| 打包菜单栏 App | `bash scripts/build-app.sh` |
| **全量验证** | `bash scripts/verify.sh` |

**声称“完成”之前，必须在本机跑通 `bash scripts/verify.sh`，并在回复里贴出最后 10 行输出。**
没有命令输出 = 没有完成。

## 3. 本机环境约束（踩过的坑，勿重复踩）

1. 只有 Command Line Tools，没有 Xcode：`xcodebuild` 不存在；`swift test` 需要
   `Package.swift` 里为测试目标显式 `-load-plugin-library .../libTestingMacros.dylib`，
   否则宏插件找不到（该配置已存在，勿删）。
2. **SwiftUI 不可用**：CLT 缺少 `SwiftUIMacros`，`@State` 等宏编不过。GUI 一律用 AppKit，
   程序化布局，不用 SwiftUI、不用 XIB/Storyboard。
3. **XCTest 不可用**：测试只用 Swift Testing（`@Test`、`#expect`）。
4. 不要裸跑 `lsof`（全表扫描会挂死数十秒）；必须限定挂载点：
   `lsof -n -P -F pcuftan -- <mount>`。
5. `ps` 的 `comm` 会截断到 16 字符；要完整路径用 `proc_pidpath`。
6. 卸载成功与否以 `getmntinfo` 的实际挂载状态为准，不要信 `diskutil` 退出码
   （已实测：退出码 1 但卷已卸载）。
7. 涉及 `sudo`/管理员操作时，不要假设已有免密；产品内用
   `osascript ... with administrator privileges` 弹一次授权，测试里不要触发它。

## 4. 工作流程

1. 读任务契约 `tasks/TASK-xxxx.md`：确认目标、验收标准、inScope、outOfScope、验证命令。
2. 契约缺失或自相矛盾 → **停下来**，列出具体问题，不要自行补全需求。
3. 先写会失败的验收测试，再写实现（做不到测试先行时，至少先写测试再声称完成）。
4. 只改 inScope 内的文件。
5. 跑 `bash scripts/verify.sh`，全绿。
6. 提交；PR 描述逐条对应验收标准。
7. 等独立评审。评审不通过 → 按 findings 修复，不辩解、不绕过、不缩小验收标准。

## 5. 硬性规则（违反即打回）

1. **不得修改测试来让测试通过。** 测试文件（`Tests/`、`*.test.*`、`*.snap`）的改动必须在 PR 里单独说明理由。
2. **不得删除、跳过、弱化断言**，不得把真实依赖 mock 成恒定通过。
3. **不得越界。** inScope 之外的文件一律不动；确实需要改，先停下来说明原因，等契约更新。
4. **不得擅自引入依赖**（新包、新框架、新服务、新配置项）。需要时先给理由与替代方案，获批后再加。
5. **不得 force push，不得改写已推送的历史。**
6. **不得用注释掉代码、`!` 强解包掩盖问题、放宽 lint 规则来消除报错。**
7. **不得修改 CI/验证脚本的判定逻辑来让流水线变绿**；验证命令本身跑不通时，先修环境或如实报告。
8. **不得在未运行验证时声称完成**，也不得用“应该”“大概”“理论上”代替命令输出。
9. **不得在未告知用户的情况下卸载真实磁盘**：对真实卷运行 `unmount` 属于用户可见操作，
   开发/测试只用临时磁盘映像（`scripts/e2e.sh` 已如此）。

## 6. 代码约定

- 平台 API 用 `Darwin`/`Foundation`/`AppKit`；系统调用错误要转成领域错误类型。
- 新逻辑必须有测试；修 bug 必须先有能复现的测试。
- 所有面向用户的文案走 `L10n.t("中文", "English")`（`Sources/EjectorCore/L10n.swift`），
  两种语言同时写，不要只留中文；截图用 `--lang` 强制语言，别改系统语言去适配截图。
- 公共接口变更必须同步更新 README / 契约文件。
- 重要技术取舍写 ADR（`docs/adr/`），不要只留在对话记录里。
- 不在范围内发现的问题 → 记到 `tasks/BACKLOG.md`，不要顺手改。

## 7. 提交与 PR

- Conventional Commits：`feat|fix|refactor|test|docs|chore(scope): 摘要`
- 每个 commit 引用需求 ID，例如：`feat(core): 解析 DA dissenter (TASK-0001)`
- PR 必须包含：关联需求、验收标准勾选、`bash scripts/verify.sh` 输出、风险与回滚方式。
- 一个 PR 只做一件事；diff 超过 ~400 行先考虑拆分。

## 8. 不确定时

- 需求有歧义 → 停下来问，给 2–3 个选项和各自影响，不要猜。
- 验证命令本身跑不通 → 先修环境或如实报告，不要绕过检查。
- 拿不准是否越界 → 按“不越界”处理，先问。
