#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

OPENWRT_DIR="${1:-${OPENWRT_DIR:-}}"
[ -n "$OPENWRT_DIR" ] || die "用法: $0 <openwrt-dir>"
need_dir "$OPENWRT_DIR"

TARGET_MK="$OPENWRT_DIR/include/target.mk"
need_file "$TARGET_MK"

log "正在把 include/target.mk 中的默认 -Os 优化替换为 -O2"
sed -i -E 's/(^|[[:space:]])-Os([[:space:]]|$)/\1-O2\2/g' "$TARGET_MK"

log "编译优化已应用"
