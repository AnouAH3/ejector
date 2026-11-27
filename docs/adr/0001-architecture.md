# ADR-0001：Ejector 的架构与关键技术取舍

日期：2026-11-26
状态：已采纳

## 背景

目标：macOS 上推出外置磁盘被拒绝时，指出具体占用进程并允许结束它。
约束：开发机只有 Command Line Tools（无 Xcode），用户要求轻量、平时零特权。

## 决策

### 1. AppKit，而非 SwiftUI

CLT 安装缺少 `SwiftUIMacros` 插件：任何 `@State` 都报
`external macro implementation type 'SwiftUIMacros.StateMacro' could not be found`。
菜单栏 App 的 UI 规模很小，AppKit 程序化布局完全够用，且不依赖 Xcode 工程。
**代价**：没有 SwiftUI 的声明式状态管理，UI 代码略冗长。可接受。

### 2. 用“卸载失败 + Disk Arbitration 指认”作为权威信息源

系统 GUI 弹窗不告诉用户是谁；但 `diskutil unmount` 失败时会在输出中给出：

```
Volume X on diskNsM failed to unmount: dissented by PID 73316 (/path/to/executable)
Dissenter parent PPID 73297 (/bin/bash)
```

这是内核/DA 的权威指认，连 root 进程（`mds`、`fseventsd`）也能指名。
尝试卸载本身无副作用（失败不改变任何磁盘状态），因此“诊断”就是“先试着卸载”。
**备选**：`lsof` 单独作为信息源 —— 不够，因为非 root 看不到 root 进程，且 DA dissenter 不一定持有文件。
**结论**：DA 指认为主（谁拒绝了），`lsof` 补充（它在做什么）。

### 3. 每次只报一个 dissenter → 循环“卸载→解析→结束→重试”

实测两个占用者时，第 1 次只报 PID A，结束后第 2 次才报 PID B。
因此引擎 API 设计成 `diagnose` 可重复调用，CLI `unmount --kill` 最多循环 5 轮。

### 4. 卸载成功以挂载表为准，不信 `diskutil` 退出码

实测出现 `Unmount failed for /Volumes/X` 且退出码 1，但卷已从挂载表消失。
**结论**：`DiagnosisResult.unmounted` 取 `getmntinfo` 的实际状态。

### 5. 平时零特权，root 操作按需一次授权

不安装 privileged helper、不要求签名/公证。需要结束 root 进程时调用：

```
osascript -e 'do shell script "/bin/kill -s KILL <pids>" with administrator privileges'
```

一次授权批量结束；识别 `-128` / `User canceled` 为用户取消。
**备选**：`AuthorizationExecuteWithPrivileges`（已废弃）、SMJobBless helper（重、需要签名）。
**代价**：每次 root 操作弹一次密码。对低频操作可接受。

### 6. 测试用 Swift Testing（XCTest 不可用）

CLT 没有 XCTest.framework；Swift Testing 可用，但 `swift test` 的 swift-driver 不会自动加载
`libTestingMacros.dylib`，故在 `Package.swift` 的测试目标里显式 `-load-plugin-library`。
这是本机工具链限制，不是产品依赖。

### 7. 不做自动接管系统的卸载流程

MVP 是“用户点菜单栏 → 看清楚 → 结束 → 复查”。拦截系统 Eject 事件需要额外机制
（DA 回调/事件监听），复杂度高且易误伤。放进 BACKLOG。

## 后果

- 正面：内核逻辑与 UI 分离、可单测；真实磁盘 e2e 可覆盖完整链路；零常驻特权。
- 负面：SwiftUI 不可用；root 场景依赖系统授权对话框；Spotlight 等守护进程可能被立即拉起（界面已提示）。
