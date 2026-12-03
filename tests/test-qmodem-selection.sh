#!/usr/bin/env bash
# QModem 选择自检：确认 feed 与包清单一致，且互斥组件被禁用。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

grep -q 'src-git qmodem https://github.com/FUjr/QModem.git;main' \
  "$PROJECT_DIR/feeds/third-party.feeds" || { echo "缺少 QModem feed"; exit 1; }

pkg="$PROJECT_DIR/profiles/m87x/packages.txt"
grep -q '^qmodem$' "$pkg" || { echo "缺少 qmodem 包"; exit 1; }
grep -q '^luci-app-qmodem-next$' "$pkg" || { echo "缺少 luci-app-qmodem-next"; exit 1; }
grep -q '^-luci-app-qmodem$' "$pkg" || { echo "未禁用 luci-app-qmodem"; exit 1; }
grep -q '^-modemmanager$' "$pkg" || { echo "未禁用 modemmanager"; exit 1; }
grep -q '^-luci-proto-modemmanager$' "$pkg" || { echo "未禁用 luci-proto-modemmanager"; exit 1; }

echo "OK: QModem 选择自检通过"
