#!/usr/bin/env bash
# 全量验证：构建 → 单元测试 → 真实磁盘映像端到端 → App 打包 → CLI 冒烟。
set -euo pipefail

cd "$(dirname "$0")/.."

echo "==> swift build"
swift build

echo "==> swift test"
swift test

echo "==> e2e（真实 APFS 磁盘映像 + 真实占用进程）"
bash scripts/e2e.sh

echo "==> build-app"
bash scripts/build-app.sh

echo "==> CLI 冒烟：ejectorctl list"
.build/debug/ejectorctl list

echo
echo "VERIFY OK"
