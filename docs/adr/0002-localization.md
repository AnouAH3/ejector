# ADR-0002：手写双语字符串表，而不是 .strings 本地化包

- 状态：已采纳
- 日期：2026-11-27

## 背景

MVP 需要中英文两种界面，并且需要按语言生成 README 截图。CLT 环境下没有 Xcode
工程，`Bundle.localizedString` 依赖 `.lproj` 资源目录，而 SwiftPM 的资源打包在
ad-hoc 命令行 App 里还要额外处理 `Bundle.module`；对一个只有约 60 条文案的 App
来说，成本高于收益。

## 决策

1. 所有文案写在代码里：`L10n.t("中文", "English")`，中文为主、英文为副。
2. 语言来源优先级：`--lang zh|en` → `--lang=zh|en` → `EJECTOR_LANG` → 系统首选语言。
3. 截图模式（`--snapshot`、`--demo-window`）复用同一套字符串，`--lang` 直接生效。

## 后果

- 好处：零资源文件、CLI 与 GUI 共用、截图可强制语言、编译期就能发现缺失参数。
- 代价：新增语言要改代码；文案与逻辑在同一文件里，需要靠 review 保证两种语言同步。
- 何时重审：语言数超过 3 种，或需要社区翻译时，迁移到 `.strings`/`.xcstrings`。
