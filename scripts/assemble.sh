#!/bin/bash
# 组装 OmniFive：编译宿主 -> build/OmniFive.app（仅宿主）+ build/Modules（四个独立模块）。
#
# 用法：
#   ./scripts/assemble.sh \
#     --atoll /path/to/Atoll.app \
#     --altswitch /path/to/AltSwitch.app \
#     --ocomenu /path/to/Ocomenu.app \
#     --mukong /path/to/MuKong.app
#
# 未传入的模块会依次尝试 $MODULES_DIR、~/Library/Application Support/OmniFive/Modules 与 /Applications 下的同名应用。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="OmniFive"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
APP="$BUILD_DIR/$APP_NAME.app"
MODULES_STAGE="$BUILD_DIR/Modules"
MODULES_DIR="${MODULES_DIR:-}"

ATOLL_APP="${ATOLL_APP:-}"
ALTSWITCH_APP="${ALTSWITCH_APP:-}"
OCOMENU_APP="${OCOMENU_APP:-}"
MUKONG_APP="${MUKONG_APP:-}"
SKIP_BUILD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --atoll) ATOLL_APP="$2"; shift 2 ;;
    --altswitch) ALTSWITCH_APP="$2"; shift 2 ;;
    --ocomenu) OCOMENU_APP="$2"; shift 2 ;;
    --mukong) MUKONG_APP="$2"; shift 2 ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

resolve_module() {
  local name="$1" override="$2"
  if [[ -n "$override" ]]; then echo "$override"; return; fi
  if [[ -n "$MODULES_DIR" && -d "$MODULES_DIR/$name.app" ]]; then echo "$MODULES_DIR/$name.app"; return; fi
  local installed="$HOME/Library/Application Support/OmniFive/Modules/$name.app"
  if [[ -d "$installed" ]]; then echo "$installed"; return; fi
  if [[ -d "/Applications/$name.app" ]]; then echo "/Applications/$name.app"; return; fi
  echo ""
}

ATOLL_APP="$(resolve_module Atoll "$ATOLL_APP")"
ALTSWITCH_APP="$(resolve_module AltSwitch "$ALTSWITCH_APP")"
OCOMENU_APP="$(resolve_module Ocomenu "$OCOMENU_APP")"
MUKONG_APP="$(resolve_module MuKong "$MUKONG_APP")"

for pair in "Atoll:$ATOLL_APP" "AltSwitch:$ALTSWITCH_APP" "Ocomenu:$OCOMENU_APP" "MuKong:$MUKONG_APP"; do
  name="${pair%%:*}"; path="${pair#*:}"
  if [[ -z "$path" || ! -d "$path" ]]; then
    echo "缺少模块 $name.app，请用 --$(echo "$name" | tr '[:upper:]' '[:lower:]') 指定路径" >&2
    exit 1
  fi
done

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  echo "==> swift build -c release"
  (cd "$ROOT" && swift build -c release)
fi

BINARY="$ROOT/.build/release/$APP_NAME"
if [[ ! -x "$BINARY" ]]; then
  BINARY="$(find "$ROOT/.build" -type f -name "$APP_NAME" -perm +111 2>/dev/null | grep -E "release/$APP_NAME$" | head -1 || true)"
fi
if [[ ! -x "$BINARY" ]]; then
  echo "找不到编译产物 $APP_NAME" >&2
  exit 1
fi

echo "==> 组装宿主 $APP"
rm -rf "$APP" "$MODULES_STAGE"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$MODULES_STAGE"
cp "$BINARY" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf "APPL????" > "$APP/Contents/PkgInfo"

echo "==> 暂存模块到 ${MODULES_STAGE}（保持原始签名，不修改模块包）"
for item in "Atoll:$ATOLL_APP" "AltSwitch:$ALTSWITCH_APP" "Ocomenu:$OCOMENU_APP" "MuKong:$MUKONG_APP"; do
  name="${item%%:*}"; src="${item#*:}"
  ditto "$src" "$MODULES_STAGE/$name.app"
done

echo "==> 签名宿主"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "    signature: $(codesign -dv "$APP" 2>&1 | grep -E '^Signature' | head -1)"

echo "==> 完成"
du -sh "$APP" | sed 's/^/    宿主: /'
du -sh "$MODULES_STAGE" | sed 's/^/    模块: /'
du -sh "$MODULES_STAGE"/*.app | sort -hr | sed 's/^/      /'