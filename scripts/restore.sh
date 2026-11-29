#!/bin/bash
# 还原 Navicat 18 原版（从 .orig.app 备份）
set -euo pipefail
APP="${1:-/Applications/Navicat Premium 18.app}"
ORIG="${APP%.app}.orig.app"

if [ -d "$ORIG" ]; then
  echo "[*] 删除补丁版: $APP"
  rm -rf "$APP"
  echo "[*] 还原备份: $ORIG -> $APP"
  mv "$ORIG" "$APP"
  echo "[+] 已还原原版"
else
  echo "[!] 没找到备份: $ORIG"
  echo "    如果备份已删，重新下载官方 dmg 安装即可恢复原版。"
fi
