#!/bin/bash
# 安装 OmniFive：宿主 -> /Applications/OmniFive.app，模块 -> ~/Library/Application Support/OmniFive/Modules。
# 旧版五个独立 .app 不会被删除（仅退出并移除其登录项），确认无误后可自行删除。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC_APP="${1:-$ROOT/build/OmniFive.app}"
SRC_MODULES="${2:-$ROOT/build/Modules}"
DEST_APP="/Applications/OmniFive.app"
SUPPORT_DIR="$HOME/Library/Application Support/OmniFive"
DEST_MODULES="$SUPPORT_DIR/Modules"

if [[ ! -d "$SRC_APP" || ! -d "$SRC_MODULES" ]]; then
  echo "找不到 $SRC_APP 或 $SRC_MODULES，请先运行 ./scripts/assemble.sh" >&2
  exit 1
fi

echo "==> 退出正在运行的 OmniFive 与旧版独立应用"
osascript -e 'tell application "OmniFive" to quit' >/dev/null 2>&1 || true
pkill -x OmniFive 2>/dev/null || true
for name in Atoll AltSwitch Ocomenu TerminalHotKey MuKong; do
  killall -TERM "$name" 2>/dev/null || true
done
sleep 1
for name in Atoll AltSwitch Ocomenu TerminalHotKey MuKong; do
  killall -KILL "$name" 2>/dev/null || true
done

echo "==> 移除旧版应用的登录项"
for name in Atoll AltSwitch Ocomenu TerminalHotKey MuKong; do
  osascript -e "tell application \"System Events\" to delete (every login item whose name is \"$name\")" >/dev/null 2>&1 || true
done

echo "==> 安装宿主到 $DEST_APP"
rm -rf "$DEST_APP"
ditto "$SRC_APP" "$DEST_APP"
xattr -dr com.apple.quarantine "$DEST_APP" 2>/dev/null || true
codesign --verify --strict "$DEST_APP"

echo "==> 安装模块到 $DEST_MODULES"
mkdir -p "$SUPPORT_DIR"
rm -rf "$DEST_MODULES"
ditto "$SRC_MODULES" "$DEST_MODULES"
xattr -dr com.apple.quarantine "$DEST_MODULES" 2>/dev/null || true

echo "==> 启动 OmniFive（首次启动会自动注册登录项）"
open "$DEST_APP"
echo "完成。"