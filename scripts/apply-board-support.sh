#!/usr/bin/env bash

# 把 Widora MangoPi M87X（MediaTek MT7987A，mainline 归在 filogic 子目标）的板级支持
# 注入 openwrt/openwrt 源码树。
#
# 上游 openwrt/openwrt 已有 MT7987 SoC 支持（dts/mt7987.dtsi、mt7987a.dtsi 和一批
# MT7987 设备），但没有 Widora MangoPi M87X 这个设备。本脚本负责：
#   1) 放置板级内核 DTS       -> target/linux/mediatek/dts/
#   2) 追加设备定义与镜像配方 -> target/linux/mediatek/image/filogic.mk
#   3) 放置预编译引导二进制   -> board-support/m87x/（BL2 + FIP，镜像配方直接引用）
#
# DTS 按内核版本选择：
#   1) board/m87x/kernel/<KERNEL_PATCHVER>/dts/  专用副本（存在时优先）
#   2) board/m87x/kernel/base/dts/               通用基线（回退）
#
# 全部操作都是“复制 + 追加”，不修改已有行内容；重复执行安全（幂等）。
#
# 用法: apply-board-support.sh <openwrt-dir>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

OPENWRT_DIR="${1:-${OPENWRT_DIR:-}}"
[ -n "$OPENWRT_DIR" ] || die "用法: $0 <openwrt-dir>"
need_dir "$OPENWRT_DIR"

PROJECT_DIR="${PROJECT_DIR:-$(project_dir)}"
# BOARD_DIR 允许覆盖，便于回归测试指向临时目录
BOARD_DIR="${BOARD_DIR:-$PROJECT_DIR/board/m87x}"
need_dir "$BOARD_DIR"

MEDIATEK_MK="$OPENWRT_DIR/target/linux/mediatek/Makefile"
FILOGIC_MK="$OPENWRT_DIR/target/linux/mediatek/image/filogic.mk"
KERNEL_DTS_DIR="$OPENWRT_DIR/target/linux/mediatek/dts"
BOOT_SUPPORT_DIR="$OPENWRT_DIR/board-support/m87x"

need_file "$MEDIATEK_MK"
need_file "$FILOGIC_MK"

kernel_patchver="$(
  awk -F ':=' '/^KERNEL_PATCHVER:=/ { gsub(/[[:space:]]/, "", $2); print $2; exit }' "$MEDIATEK_MK"
)"
[ -n "$kernel_patchver" ] || die "无法从 ${MEDIATEK_MK#"$OPENWRT_DIR"/} 检测 KERNEL_PATCHVER"

log "检测到 mediatek KERNEL_PATCHVER=$kernel_patchver"

# ---------------------------------------------------------------
# 1. 选择并放置内核 DTS
# ---------------------------------------------------------------
if [ -d "$BOARD_DIR/kernel/$kernel_patchver/dts" ]; then
  dts_src="$BOARD_DIR/kernel/$kernel_patchver/dts"
  dts_kind="专用（kernel/$kernel_patchver）"
else
  dts_src="$BOARD_DIR/kernel/base/dts"
  dts_kind="通用基线（kernel/base）"
  warn "内核 $kernel_patchver 没有专用 DTS 集，回退到 kernel/base。"
fi

need_dir "$dts_src"
need_file "$dts_src/mt7987a-widora-mangopi-m87x.dts"

mkdir -p "$KERNEL_DTS_DIR"
for dts in "$dts_src"/*.dts "$dts_src"/*.dtsi; do
  [ -f "$dts" ] || continue
  cp -f "$dts" "$KERNEL_DTS_DIR/"
  log "已放置内核 DTS: target/linux/mediatek/dts/$(basename "$dts")"
done

need_file "$KERNEL_DTS_DIR/mt7987a-widora-mangopi-m87x.dts"

# ---------------------------------------------------------------
# 2. 设备定义（target/linux/mediatek/image/filogic.mk）
# ---------------------------------------------------------------
if grep -q '^define Device/widora_mangopi-m87x$' "$FILOGIC_MK"; then
  log "设备定义 widora_mangopi-m87x 已存在，跳过"
else
  need_file "$BOARD_DIR/mediatek-filogic-device.mk"
  {
    printf '\n'
    cat "$BOARD_DIR/mediatek-filogic-device.mk"
  } >> "$FILOGIC_MK"
  log "已追加设备定义 widora_mangopi-m87x 到 ${FILOGIC_MK#"$OPENWRT_DIR"/}"
fi

grep -q '^define Device/widora_mangopi-m87x$' "$FILOGIC_MK" \
  || die "设备定义追加失败：$FILOGIC_MK 中找不到 define Device/widora_mangopi-m87x"
grep -q '^TARGET_DEVICES += widora_mangopi-m87x$' "$FILOGIC_MK" \
  || die "设备注册失败：$FILOGIC_MK 中找不到 TARGET_DEVICES += widora_mangopi-m87x"

# ---------------------------------------------------------------
# 3. 预编译引导二进制（BL2 + FIP）
# ---------------------------------------------------------------
need_file "$BOARD_DIR/prebuilt/mt7987-sdmmc-comb-bl2.img"
need_file "$BOARD_DIR/prebuilt/mt7987_m87x-u-boot.fip"

mkdir -p "$BOOT_SUPPORT_DIR"
cp -f "$BOARD_DIR/prebuilt/mt7987-sdmmc-comb-bl2.img" "$BOOT_SUPPORT_DIR/"
cp -f "$BOARD_DIR/prebuilt/mt7987_m87x-u-boot.fip" "$BOOT_SUPPORT_DIR/"
log "已放置预编译引导二进制: board-support/m87x/"

# ---------------------------------------------------------------
# 4. 自检与摘要
# ---------------------------------------------------------------
need_file "$KERNEL_DTS_DIR/mt7987a-widora-mangopi-m87x.dts"
need_file "$BOOT_SUPPORT_DIR/mt7987-sdmmc-comb-bl2.img"
need_file "$BOOT_SUPPORT_DIR/mt7987_m87x-u-boot.fip"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    printf '## M87X 板级支持\n\n'
    printf '| 项目 | 值 |\n'
    printf '| --- | --- |\n'
    printf '| 设备 | `widora_mangopi-m87x` |\n'
    printf '| SoC | `MediaTek MT7987A` |\n'
    printf '| 子目标 | `filogic` |\n'
    printf '| 内核补丁版本 | `%s` |\n' "$kernel_patchver"
    printf '| 设备 DTS 来源 | %s |\n' "$dts_kind"
    printf '| 引导方式 | 预编译 BL2 + FIP（来自已验证固件） |\n'
  } >> "$GITHUB_STEP_SUMMARY"
fi

log "M87X 板级支持注入完成（DTS 来源：$dts_kind；内核：$kernel_patchver）"
