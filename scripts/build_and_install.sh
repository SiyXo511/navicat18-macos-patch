#!/bin/bash
# 构建并安装 Navicat 18 (macOS) 永久试用补丁版
# 用法: ./scripts/build_and_install.sh [/Applications/Navicat Premium 18.app]
set -euo pipefail

APP_SRC="${1:-/Applications/Navicat Premium 18.app}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
BUILD="$WORK/Navicat Premium 18.app"
ORIG="${APP_SRC%.app}.orig.app"

cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

[ -d "$APP_SRC" ] || { echo "[x] 找不到 $APP_SRC，请先安装官方版"; exit 1; }
if pgrep -f "Navicat Premium" >/dev/null 2>&1; then
  echo "[!] 检测到 Navicat 正在运行，请先完全退出（Cmd+Q 或 pkill）再执行。"
  exit 1
fi
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_SRC/Contents/Info.plist" 2>/dev/null || echo "?")
echo "[*] 源 App: $APP_SRC (版本 $VER)"

echo "[*] 复制到临时目录…"
ditto "$APP_SRC" "$BUILD"

LIBCC="$BUILD/Contents/Frameworks/libcc.dylib"
[ -f "$LIBCC" ] || { echo "[x] 找不到 libcc.dylib"; exit 1; }

echo "[*] 打补丁…"
python3 "$HERE/scripts/patch_libcc.py" "$LIBCC"

echo "[*] ad-hoc 重签名…"
codesign --force --deep --sign - --entitlements "$HERE/resources/entitlements.plist" "$BUILD"
codesign --verify --deep --strict "$BUILD" && echo "[+] 签名校验通过"

if [ ! -d "$ORIG" ]; then
  echo "[*] 备份原版 -> $ORIG"
  mv "$APP_SRC" "$ORIG"
else
  echo "[!] 已存在备份 $ORIG（不覆盖）"
  rm -rf "$APP_SRC"
fi

echo "[*] 安装 -> $APP_SRC"
ditto "$BUILD" "$APP_SRC"

echo "[+] 完成！启动: open -a \"$APP_SRC\""
echo "    建议接着关闭自动更新: $HERE/scripts/disable_update.sh"
