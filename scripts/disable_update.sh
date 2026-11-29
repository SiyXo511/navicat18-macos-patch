#!/bin/bash
# 关闭 Navicat 的 Sparkle 自动更新（防止更新覆盖补丁）
set -euo pipefail
BID="com.navicat.NavicatPremium"
P="$HOME/Library/Preferences/$BID.plist"

# 注意：用完整路径写入，避免 defaults 被沙盒容器重定向
defaults write "$P" SUEnableAutomaticChecks -bool false
defaults write "$P" SUAutomaticallyUpdate    -bool false
defaults write "$P" SUHasLaunchedBefore      -bool true

echo "[+] 已关闭自动更新："
defaults read "$P" SUEnableAutomaticChecks  | sed 's/^/    SUEnableAutomaticChecks = /'
defaults read "$P" SUAutomaticallyUpdate    | sed 's/^/    SUAutomaticallyUpdate    = /'
echo "    重启 Navicat 后生效。菜单里的「检查更新…」是手动入口，不要点。"
