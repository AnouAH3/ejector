#!/usr/bin/env bash
# 端到端验证：真实 APFS 磁盘映像 + 真实占用进程，走完
# 「诊断 → 不结束进程时卸载失败 → 结束进程后卸载成功」的完整链路。
set -euo pipefail

cd "$(dirname "$0")/.."

VOLNAME="EjectorE2E-$$"
MOUNT="/Volumes/$VOLNAME"
WORK="$(mktemp -d)"
DMG="$WORK/$VOLNAME.dmg"
BIN=".build/debug/ejectorctl"
HOLDER_PID=""

log() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nE2E FAILED: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if [[ -n "$HOLDER_PID" ]] && kill -0 "$HOLDER_PID" 2>/dev/null; then
        kill -9 "$HOLDER_PID" 2>/dev/null || true
    fi
    if mount | grep -q " on $MOUNT "; then
        diskutil unmount force "$MOUNT" >/dev/null 2>&1 || true
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

log "构建"
swift build -q
[[ -x "$BIN" ]] || fail "找不到 $BIN"

log "创建并挂载临时 APFS 磁盘映像 ($VOLNAME)"
hdiutil create -size 128m -fs APFS -volname "$VOLNAME" -ov "$DMG" >/dev/null
hdiutil attach -nobrowse -mountpoint "$MOUNT" "$DMG" >/dev/null
mount | grep -q " on $MOUNT " || fail "映像未挂载到 $MOUNT"
"$BIN" list | grep -q "$VOLNAME" || fail "list 未发现测试卷 $VOLNAME"

log "用 python 把工作目录放在该磁盘上（模拟真实占用）"
python3 -c 'import os, sys, time; os.chdir(sys.argv[1]); time.sleep(300)' "$MOUNT" &
HOLDER_PID=$!
sleep 0.5

log "1/4 diagnose：应识别出占用进程并返回 2"
set +e
OUT="$("$BIN" diagnose "$MOUNT" 2>&1)"
CODE=$?
set -e
printf '%s\n' "$OUT"
[[ $CODE -eq 2 ]] || fail "diagnose 退出码应为 2，实际 $CODE"
grep -q "系统指认" <<<"$OUT" || fail "diagnose 未给出 DiskArbitration 指认"
grep -q "工作目录" <<<"$OUT" || fail "diagnose 未识别出工作目录占用"

log "2/4 holders：应列出占用 pid"
"$BIN" holders "$MOUNT" | grep -q "$HOLDER_PID" || fail "holders 未列出 PID $HOLDER_PID"

log "3/4 unmount（不结束进程）：应失败并返回 2"
set +e
OUT="$("$BIN" unmount "$MOUNT" 2>&1)"
CODE=$?
set -e
printf '%s\n' "$OUT"
[[ $CODE -eq 2 ]] || fail "unmount 无 --kill 应返回 2，实际 $CODE"
mount | grep -q " on $MOUNT " || fail "卷不该消失"

log "4/4 unmount --kill：结束占用进程并卸载成功"
set +e
OUT="$("$BIN" unmount "$MOUNT" --kill 2>&1)"
CODE=$?
set -e
printf '%s\n' "$OUT"
[[ $CODE -eq 0 ]] || fail "unmount --kill 应返回 0，实际 $CODE"
sleep 0.3
mount | grep -q " on $MOUNT " && fail "结束进程后卷仍然挂载"
HOLDER_PID=""

log "E2E OK"
