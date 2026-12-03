#!/usr/bin/env bash

# DTS 标签预检：确认 M87X 板级 DTS 引用的每个 `&label` 在当前内核源码树里都存在。
#
# 依赖：先执行 `make target/linux/prepare`。拿不到内核树时只告警不阻塞，
# 真正的 DTS 验证交给编译阶段（dtc）。
#
# 用法: check-dts-labels.sh <openwrt-dir>
# 环境变量：
#   KERNEL_DIR  直接指定内核源码树（默认自动在 build_dir 里找）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

OPENWRT_DIR="${1:-${OPENWRT_DIR:-}}"
[ -n "$OPENWRT_DIR" ] || die "用法: $0 <openwrt-dir>"
need_dir "$OPENWRT_DIR"

PROJECT_DIR="${PROJECT_DIR:-$(project_dir)}"
MEDIATEK_MK="$OPENWRT_DIR/target/linux/mediatek/Makefile"
need_file "$MEDIATEK_MK"

kernel_patchver="$(
  awk -F ':=' '/^KERNEL_PATCHVER:=/ { gsub(/[[:space:]]/, "", $2); print $2; exit }' "$MEDIATEK_MK"
)"
[ -n "$kernel_patchver" ] || die "无法检测 mediatek KERNEL_PATCHVER"

# ---------------------------------------------------------------
# 定位已准备的内核源码树
# ---------------------------------------------------------------
kernel_dir="${KERNEL_DIR:-}"
if [ -z "$kernel_dir" ]; then
  shopt -s nullglob
  for candidate in "$OPENWRT_DIR"/build_dir/target-*/linux-*/; do
    [ -d "$candidate/arch/arm64/boot/dts/mediatek" ] || continue
    kernel_dir="$candidate"
    break
  done
  shopt -u nullglob
fi

if [ -z "$kernel_dir" ]; then
  warn "没有找到已准备的内核源码树，跳过标签预检（编译阶段会真正验证 DTS）"
  exit 0
fi
need_dir "$kernel_dir"

kern_dts_dir="$kernel_dir/arch/arm64/boot/dts/mediatek"
need_dir "$kern_dts_dir"

# ---------------------------------------------------------------
# 我们注入的 DTS
# ---------------------------------------------------------------
our_dts="$OPENWRT_DIR/target/linux/mediatek/dts/mt7987a-widora-mangopi-m87x.dts"
need_file "$our_dts"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
provided="$tmp_dir/provided"
refs="$tmp_dir/refs"

collect_labels() {
  awk '
    /^[ \t]*[A-Za-z0-9_]+[ \t]*:/ {
      line = $0
      sub(/^[ \t]+/, "", line)
      sub(/[ \t]*:.*/, "", line)
      print line
    }
  ' "$@" 2>/dev/null || true
}

# 以 mt7987*.dtsi（SoC 级）为种子，解析 #include 闭包；加上我们自己的板级 DTS。
shopt -s nullglob
seed_files=("$kern_dts_dir"/mt7987*.dtsi)
our_files=("$OPENWRT_DIR/target/linux/mediatek/dts"/mt7987a-widora-mangopi-m87x.dts)
shopt -u nullglob

[ "${#seed_files[@]}" -gt 0 ] || die "内核树里没有任何 mt7987*.dtsi 文件：$kern_dts_dir"

declare -A seen=()
queue=()
for f in "${seed_files[@]}"; do queue+=("$(basename "$f")"); done
for f in "${our_files[@]}"; do
  while IFS= read -r inc; do
    [ -n "$inc" ] || continue
    [ -f "$kern_dts_dir/$inc" ] && queue+=("$inc")
  done < <(sed -n 's/^[[:space:]]*#include[[:space:]]*"\([^"]*\)".*/\1/p' "$f")
done

reachable=()
while [ "${#queue[@]}" -gt 0 ]; do
  current="${queue[0]}"
  queue=("${queue[@]:1}")
  [ -n "$current" ] || continue
  [ -n "${seen[$current]:-}" ] && continue
  seen[$current]=1
  [ -f "$kern_dts_dir/$current" ] || continue
  reachable+=("$kern_dts_dir/$current")
  while IFS= read -r inc; do
    [ -n "$inc" ] || continue
    [ -f "$kern_dts_dir/$inc" ] || continue
    [ -n "${seen[$inc]:-}" ] || queue+=("$inc")
  done < <(sed -n 's/^[[:space:]]*#include[[:space:]]*"\([^"]*\)".*/\1/p' "$kern_dts_dir/$current")
done

[ "${#reachable[@]}" -gt 0 ] || die "没有从 mt7987 DTS 解析出任何内核 dtsi 文件"

collect_labels "${reachable[@]}" >> "$provided"
collect_labels "${our_files[@]}" >> "$provided"

grep -hoE '&[A-Za-z0-9_]+' "${our_files[@]}" 2>/dev/null \
  | sed 's/^&//' >> "$refs" || true

sort -u -o "$provided" "$provided"
sort -u -o "$refs" "$refs"

ref_count="$(wc -l < "$refs" | tr -d '[:space:]')"
[ "$ref_count" -gt 0 ] || die "没有从板级 DTS 提取到任何 &label 引用"

missing="$tmp_dir/missing"
comm -23 "$refs" "$provided" > "$missing" || true
missing_count="$(wc -l < "$missing" | tr -d '[:space:]')"

log "内核 DTS 树: ${kernel_dir#"$OPENWRT_DIR"/}"
log "KERNEL_PATCHVER=$kernel_patchver，DTS 引用标签 $ref_count 个，闭包文件 ${#reachable[@]} 个"

if [ "$missing_count" -gt 0 ]; then
  echo ""
  echo "以下 &label 在当前内核树中找不到定义："
  sed 's/^/  - /' "$missing"
  echo ""
  echo "处理方式：在 board/m87x/kernel/$kernel_patchver/dts/ 放一份修正后的 DTS 副本；"
  echo "或确认是上游临时回归时，用 OPENWRT_SKIP_DTS_CHECK=1 跳过预检并观察编译结果。"
  if [ "${OPENWRT_SKIP_DTS_CHECK:-0}" = "1" ]; then
    warn "OPENWRT_SKIP_DTS_CHECK=1，按用户要求忽略上述缺失"
    exit 0
  fi
  exit 1
fi

log "DTS 标签预检通过：$ref_count 个引用全部在内核树中有定义"
