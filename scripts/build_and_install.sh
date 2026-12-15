#!/bin/bash
# 构建并安装 Navicat 18 (macOS) 永久试用补丁版
# 关键：只改 libcc.dylib 并对 libcc 做 ad-hoc 重签；主程序签名/entitlements 保持官方原样
# 用法: ./scripts/build_and_install.sh [/Applications/Navicat Premium 18.app]
set -euo pipefail

APP_SRC="${1:-}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
BUILD="$WORK/Navicat Premium 18.app"

cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

# 定位官方安装的 App：官方 dmg 默认装成 "Navicat Premium.app"；
# 为了与旧版共存也可以装成 "Navicat Premium 18.app"。两种名字都支持，也可手动传路径。
if [ -n "$APP_SRC" ] && [ ! -d "$APP_SRC" ]; then
  echo "[x] 指定的 App 路径不存在: ${APP_SRC}"
  exit 1
fi
if [ -z "$APP_SRC" ]; then
  for cand in "/Applications/Navicat Premium 18.app" "/Applications/Navicat Premium.app" \
              "$HOME/Applications/Navicat Premium 18.app" "$HOME/Applications/Navicat Premium.app"; do
    if [ -d "$cand" ]; then APP_SRC="$cand"; break; fi
  done
fi
if [ -z "$APP_SRC" ]; then
  echo "[x] 没找到 Navicat Premium 18.app，请先从官网安装官方版，或手动指定路径："
  echo "    ./scripts/build_and_install.sh \"/Applications/Navicat Premium 18.app\""
  exit 1
fi
ORIG="${APP_SRC%.app}.orig.app"

if pgrep -f "Navicat Premium" >/dev/null 2>&1; then
  echo "[!] 检测到 Navicat 正在运行，请先完全退出（Cmd+Q 或 pkill）再执行。"
  exit 1
fi

VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_SRC/Contents/Info.plist" 2>/dev/null || echo "?")
case "$VER" in
  18.*) ;;
  *) echo "[x] 这个 App 是版本 ${VER}，不是 Navicat Premium 18.x，脚本不适用。"; exit 1 ;;
esac

MAIN="$APP_SRC/Contents/MacOS/Navicat Premium"
if ! codesign -dvvv "$MAIN" 2>&1 | grep -q "Developer ID Application"; then
  echo "[x] 源 App 的主程序不是官方 Developer ID 签名。"
  echo "    如果你之前用过旧版脚本（整包 ad-hoc 重签），请先从官网重新安装官方版，再运行本脚本。"
  echo "    （整包重签会丢失 keychain-access-groups，导致保存密码报 -34018）"
  exit 1
fi

echo "[*] 源 App: ${APP_SRC} (版本 ${VER}, 官方 Developer ID 签名)"

echo "[*] 复制到临时目录…"
ditto "$APP_SRC" "$BUILD"

LIBCC="$BUILD/Contents/Frameworks/libcc.dylib"
[ -f "$LIBCC" ] || { echo "[x] 找不到 libcc.dylib"; exit 1; }

echo "[*] 打补丁…"
python3 "$HERE/scripts/patch_libcc.py" "$LIBCC"

echo "[*] 只对 libcc.dylib 做 ad-hoc 重签（主程序、entitlements、provisioning profile 保持原样）…"
codesign --force --sign - "$LIBCC"
codesign --verify "$LIBCC" && echo "[+] libcc 签名有效"
echo "[i] 提示: 整包 codesign --verify --deep 会报 nested code is modified or invalid，属预期。"

if [ ! -d "$ORIG" ]; then
  echo "[*] 备份原版 -> $ORIG"
  mv "$APP_SRC" "$ORIG"
else
  echo "[!] 已存在备份 ${ORIG}（不覆盖）"
  rm -rf "$APP_SRC"
fi

echo "[*] 安装 -> $APP_SRC"
ditto "$BUILD" "$APP_SRC"

echo "[+] 完成！启动: open -a \"$APP_SRC\""
echo "    - 若首次启动提示“已损坏/无法打开”：xattr -dr com.apple.quarantine \"$APP_SRC\""
echo "    - 建议关闭自动更新: $HERE/scripts/disable_update.sh"
