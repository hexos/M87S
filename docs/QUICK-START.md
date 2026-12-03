# 快速开始

1. 把本仓库推送到 GitHub。
2. Actions → **编译 OpenWrt M87X 固件** → Run workflow（默认 `openwrt_ref=main`）。
3. 构建完成后，在 Actions 运行页下载 artifact，其中
   `targets/mediatek/filogic/` 下是
   `openwrt-mediatek-filogic-widora_mangopi-m87x-squashfs-sdcard.img.gz`。
4. 用 balenaEtcher / Rufus / `dd` 刷入 TF 卡，插入 M87X 上电。

默认 root 密码：`password`（首次启动设置，见 `files/etc/uci-defaults/96-root-password`）。
LAN = 靠近 RTL8221 的 2.5G 口，WAN = 内置 PHY 的 2.5G 口。
