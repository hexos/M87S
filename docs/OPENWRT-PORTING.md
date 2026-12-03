# M87X 移植说明（OpenWrt mainline）

## 现状

- 上游 `openwrt/openwrt` 已支持 MediaTek MT7987 SoC（`target/linux/mediatek/dts/mt7987.dtsi`、
  `mt7987a.dtsi`），并且 `filogic` 子目标已有多块 MT7987 设备（如 BPI-R4 Lite）。
- 上游没有 **Widora MangoPi M87X** 这个设备。本仓库补齐板级支持并自动构建。

## 板级信息（从 vendor 固件 DTB 反编译还原）

| 项目 | 值 |
| --- | --- |
| SoC | MediaTek MT7987A |
| 内存 | DDR4 2GB/4GB（U-Boot 修正 memory 节点） |
| LAN | gmac0 -> HSGMII(2500base-x) -> RTL8221 2.5G PHY（MDIO addr 7） |
| WAN | gmac1 -> internal 2.5G PHY（MDIO addr 15） |
| 存储启动 | SD 卡（GPT：bl2/ubootenv/factory/fip/kernel/rootfs） |
| SPI NOR | 4MB（bl2/fip/factory/u-boot-env，各 1MB） |
| PCIe | pcie0 / pcie1 双 M.2 M-Key（Gen3 x1） |
| USB | USB3 xHCI + WCH CH634 四口 hub（`1a86:80a0` USB2 侧 / `1a86:80a1` USB3 侧），U3 端口启用，见 `docs/USB3-CH634.md` |
| 其他 | 复位键 GPIO1；LED green:net GPIO10、green:sys GPIO11；风扇 PWM2_0 |

## 网口 LED

两颗 PHY 各有两个 LED 通道（LED0 / LED1），对应网口上的两个灯窗。**DTS 里必须
把两个都写成 `led@N` 子节点**，否则 phylib 不会为缺失的那个注册 LED 设备，
PHY 只能沿用上电 strapping 的默认配置，现象就是「插了网线只亮一个灯」。

| 灯 | 节点 | 触发 |
| --- | --- | --- |
| 绿 | `led@0` | `link tx rx`，链路常亮、有收发时闪烁 |
| 黄 | `led@1` | `link`，链路常亮 |

sysfs 名称为 `mdio-bus:<phy_addr>:<color>:<function>`（LAN 是 `mdio-bus:07:*:lan`，
WAN 是 `mdio-bus:0f:*:wan`）。netdev 触发由 `files/etc/uci-defaults/98-m87x-leds`
写入 UCI：必须绑定到物理口 `eth0` / `eth1`，内核默认绑到 `br-lan`，而网桥没有
carrier，会出现「有 link 但灯不亮」。


## 注入方式

`scripts/apply-board-support.sh` 在构建前执行：

1. 把 `board/m87x/kernel/base/dts/mt7987a-widora-mangopi-m87x.dts` 复制到
   `target/linux/mediatek/dts/`（内核版本专用目录存在时优先）。
2. 把 `board/m87x/mediatek-filogic-device.mk` 追加到
   `target/linux/mediatek/image/filogic.mk`，注册 `widora_mangopi-m87x` 设备、
   自定义 GPT（`m87x-gpt`）与 SD 卡镜像配方（`squashfs-sdcard.img.gz`）。
3. 把 `board/m87x/prebuilt/` 下的 BL2/FIP 复制到 `board-support/m87x/`。

## U-Boot 为什么用预编译二进制

上游 `uboot-mediatek` 目前没有 M87X 的板级 defconfig / DDR 训练 / DTS config。
本仓库直接复用 vendor 固件中已验证可启动的 BL2 + FIP（`board/m87x/prebuilt/`），
主线只负责内核、DTB 与 rootfs。镜像配方中的 `m87x-bl2` / `m87x-fip` 直接
`cat` 这两个文件，不触发 U-Boot 源码编译。

若未来上游合并了 M87X 的 U-Boot 支持，可删掉 prebuilt 并改用
`mt7987-bl2` / `mt7987-bl31-uboot` 标准命令。

## 内核版本跟随 main

`scripts/apply-board-support.sh` 每次从 `target/linux/mediatek/Makefile` 读取
`KERNEL_PATCHVER`。main 换内核后，构建自动使用新内核；若新内核 DTS 标签变化，
`scripts/check-dts-labels.sh` 会在预检阶段报出缺失项，此时新增
`board/m87x/kernel/<新版本>/dts/` 覆盖副本即可。
