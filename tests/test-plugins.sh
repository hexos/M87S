#!/usr/bin/env bash
# 代理插件配置自检：确认 OpenClash / Passwall 的接入方式一致。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

prio="$PROJECT_DIR/feeds/priority.feeds"
srcs="$PROJECT_DIR/feeds/package-sources.conf"
pkgs="$PROJECT_DIR/profiles/m87x/packages.txt"
wf="$PROJECT_DIR/.github/workflows/build-openwrt.yml"

# Passwall 的两个 feed 必须在 priority.feeds（会被置顶）
grep -q 'src-git passwall_packages https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git;main' "$prio" \
  || { echo "priority.feeds 缺少 passwall_packages"; exit 1; }
grep -q 'src-git passwall_luci https://github.com/Openwrt-Passwall/openwrt-passwall.git;main' "$prio" \
  || { echo "priority.feeds 缺少 passwall_luci"; exit 1; }

# add-feeds.sh 必须把 priority.feeds 放在原 feeds.conf 之前
grep -q 'cat "$priority" "$FEEDS_CONF" "$incoming"' "$PROJECT_DIR/scripts/add-feeds.sh" \
  || { echo "add-feeds.sh 未把 priority.feeds 置顶"; exit 1; }

# OpenClash 以单包形式克隆
grep -q 'openclash https://github.com/vernesong/OpenClash.git master package/custom/luci-app-openclash luci-app-openclash' "$srcs" \
  || { echo "package-sources.conf 缺少 openclash"; exit 1; }

# 包清单
grep -q '^luci-app-openclash$' "$pkgs" || { echo "缺少 luci-app-openclash"; exit 1; }
grep -q '^luci-app-passwall$' "$pkgs" || { echo "缺少 luci-app-passwall"; exit 1; }
grep -q '^dnsmasq-full$' "$pkgs" || { echo "缺少 dnsmasq-full"; exit 1; }
grep -q '^-dnsmasq$' "$pkgs" || { echo "未禁用基础版 dnsmasq"; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y$' "$pkgs" || { echo "未开启 Passwall Xray"; exit 1; }
grep -q '^CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox=y$' "$pkgs" || { echo "未开启 Passwall SingBox"; exit 1; }

# 工作流必需包检查应覆盖两个插件
grep -q 'luci-app-openclash' "$wf" || { echo "workflow 未校验 luci-app-openclash"; exit 1; }
grep -q 'luci-app-passwall' "$wf" || { echo "workflow 未校验 luci-app-passwall"; exit 1; }

echo "OK: 代理插件配置自检通过"
