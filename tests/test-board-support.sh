#!/usr/bin/env bash
# 板级支持自检：不依赖 OpenWrt 源码，几秒内完成。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

dts="$PROJECT_DIR/board/m87x/kernel/base/dts/mt7987a-widora-mangopi-m87x.dts"
device_mk="$PROJECT_DIR/board/m87x/mediatek-filogic-device.mk"
prebuilt_bl2="$PROJECT_DIR/board/m87x/prebuilt/mt7987-sdmmc-comb-bl2.img"
prebuilt_fip="$PROJECT_DIR/board/m87x/prebuilt/mt7987_m87x-u-boot.fip"

for f in "$dts" "$device_mk" "$prebuilt_bl2" "$prebuilt_fip"; do
  [ -f "$f" ] || { echo "缺失: $f"; exit 1; }
done

grep -q 'compatible = "widora,mangopi-m87x"' "$dts" || { echo "DTS 缺少 board compatible"; exit 1; }
grep -q 'define Device/widora_mangopi-m87x' "$device_mk" || { echo "device mk 缺少设备定义"; exit 1; }
grep -q 'squashfs-sdcard.img.gz' "$device_mk" || { echo "device mk 缺少 SD 卡镜像"; exit 1; }
grep -q 'm87x-gpt' "$device_mk" || { echo "device mk 缺少自定义 GPT"; exit 1; }

# 预编译引导二进制大小 sanity（BL2 ~4MB，FIP 4MB）
bl2_size=$(stat -c%s "$prebuilt_bl2"); fip_size=$(stat -c%s "$prebuilt_fip")
[ "$bl2_size" -gt 3000000 ] || { echo "BL2 大小异常: $bl2_size"; exit 1; }
[ "$fip_size" -eq 4194304 ] || { echo "FIP 大小异常: $fip_size"; exit 1; }

echo "OK: 板级支持自检通过"
