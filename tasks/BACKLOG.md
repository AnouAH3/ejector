# BACKLOG（范围外，先记录不顺手改）

- 接管系统“推出”失败事件：在系统弹窗前主动给出占用者（需要监听 DA/NSWorkspace 事件）。
- Spotlight 排除：提供 `mdutil -i off/on` 开关，减少 `mds` 反复占用。
- 强制卸载（`diskutil unmount force`）：明确风险提示后提供。
- 登录项自启动（`SMAppService.mainApp`）。
- 菜单栏图标显示“有卷被占用”的状态徽标。
- 卸载成功后的“安全拔出”二次确认（目前只提示）。
- 结束进程前提示该进程可能丢失未保存数据（目前仅确认系统服务）。

## 已完成（0.2.0）

- 开机启动开关（SMAppService）与「在 Dock 中显示图标」开关。
- 一键修复循环（Repairer + 单元测试）。
- App 图标（Assets/AppIcon.icns）与 /Applications 安装说明。

## 待办

- Spotlight 索引排除助手（需要管理员）。
- 卡死卷的强制卸载确认流程。
- Developer ID 签名与公证。
