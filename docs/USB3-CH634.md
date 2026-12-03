# USB3 速率与 CH634 Hub

M87X 的 USB 子系统在 6.18 上曾被关掉 SuperSpeed（`u3p-dis-msk=0x1`），
导致 M.2 位上的 5G 模组永远只跑 USB2（480Mbps）。这里记录实际链路、
根因和当前的处理方式。

## 现象

```sh
# 模组挂在 USB2 侧
lsusb -t
# Bus 001 ... 480M
#   └─ 1-1      1a86:80a0  (USB2.0 Hub)
#        └─ 1-1.2  RM520N-EU  480M
# Bus 002 ... 20000M/x2      ← U3 根集线器在，但下面从来没有设备

cat /sys/bus/usb/devices/usb2/maxchild   # 1
ls /sys/bus/usb/devices/ | grep '^2-'    # 只有 2-0:1.0，没有 2-1
```

U3 根集线器本身是好的（`version=3.10`、`speed=20000`），但它的唯一端口
从未参与枚举。

## 硬件链路

```
MT7987
 ├─ USB2 (UTMI) ──┐
 └─ USB3 (PIPE) ──┤
                  └─ CH634 四口 USB3.2 Gen1 Hub
                       ├─ port 1..4（USB-A）
                       └─ port 2 → M.2 B-Key → RM520N-EU
```

板载 hub 是 **WCH CH634**，不是早期注释里写的 VL817。依据是枚举出的
`1a86:80a0`：CH634 手册规定默认 VID/PID 为 `1A86` + `A0h`（USB2.0 侧），
USB3.0 侧是 `A1h`，即 `1a86:80a1`。这颗芯片有独立的 SS HUB 和 USB2.0
HUB 控制器，上行 SS 只接 SoC 的 U3 端口，下行两个总线并行下发。

所以 U3 端口一关，整颗 hub 就退化成 USB2 hub，四个口下游全部 480Mbps。

## 根因

`board/m87x/kernel/base/dts/mt7987a-widora-mangopi-m87x.dts` 里：

```dts
&ssusb {
	mediatek,u3p-dis-msk = <0x1>;   /* ← 主动禁用 U3 port 0 */
};
```

`xhci-mtk` 在 `xhci_mtk_host_enable()` 里遍历 U3 端口，命中 `u3p_dis_msk`
的位就直接 `continue`，不清 `CTRL_U3_PORT_PDN|DIS`。硬件上该端口保持
上下电状态，xHCI 也不会为它注册 port，于是 `usb2` 只剩 root hub。

从设备上能确认这不是 PHY 或电源问题：

| 检查 | 结果 |
|---|---|
| `mtk-tphy` 绑定 | `soc:usb-phy@11c50000 -> mtk-tphy`，U2/U3 两个 phy 都注册 |
| PHY 校准（efuse 0x8ec/0x8ee） | `auto_load_valid=1`，`rx_imp=15`、`tx_imp=4`、`intr=39` |
| U3 根集线器 | `version=3.10 speed=20000 maxchild=1` |
| 端口能否被绑定 | uhttpd 另起端口可正常 LISTEN（排除网络/防火墙） |

## 早期为什么会掉线

老注释记录的现场是「SS hub 枚举后即断开，随后 xHCI `HC died`」。这类
链路在枚举完成后掉、并且把命令环一起拖死的形态，最常见诱因是链路进入
U1/U2/U3 低功耗后唤不回来：hub 上行停在 U1/U2，下一次取描述符超时，
xhci 反复 port reset，最后 stop endpoint / abort 命令环超时。

当前处理按这个假设做了三件事（同时都是低风险项）：

1. **恢复 U3 端口**：`mediatek,u3p-dis-msk = <0x0>`。
2. **关掉 runtime autosuspend**：`files/etc/modules.d/20-usb-core` 内容为
   `usbcore autosuspend=-1`。`usbcore` 在这套固件里是**模块**（kmodloader
   从 `/etc/modules.d/` 逐行 modprobe），模块参数只能这样下发；写进
   bootargs 的 `usbcore.autosuspend=-1` 对模块无效，别再用。
3. **给 CH634 关 LPM**：`patches/kernel/generic/998-usb-core-quirks-add-wch-ch634-hub-no-lpm.patch`
   给 `1a86:80a0` 和 `1a86:80a1` 加 `USB_QUIRK_NO_LPM`，`usb_enable_lpm()`
   会直接返回，上行保持 U0。主线对 VL817 hub 也是这么处理的。

注意 `mt7987.dtsi` 自带的 `usb2-lpm-disable` 只作用于 USB2 侧，管不到
USB3 的 U1/U2。

## 验证

刷机后：

```sh
# 1. SS 侧 hub 应该出现
lsusb -t
# Bus 002 ... 20000M/x2
#   └─ 2-1      1a86:80a1  (USB3 Hub)
#        └─ 2-1.2  RM520N-EU  5000M

# 2. 速率为 5000（或 10000）
cat /sys/bus/usb/devices/2-1.2/speed

# 3. LPM 已禁用
cat /sys/bus/usb/devices/2-1/power/u1_timeout   # 0
cat /sys/bus/usb/devices/2-1/power/u2_timeout   # 0
```

5000M 下链路可用带宽约 400MB/s，远高于 5G 空口，模组不再是瓶颈。

## 回滚

如果刷完出现 `HC died` 且模组彻底不认，按顺序回滚：

1. 只把 `u3p-dis-msk` 改回 `<0x1>`，重新编译 —— 回到「USB2 但稳定」。
2. 若第 1 步仍不稳（U3 端口在 probe 阶段就报 `clocks are not stable`），
   把 `&tphyu3port0` 的 `status` 改回 `disabled`。

modules.d 里的 autosuspend 和 quirks 补丁不用回滚：它们只在 U3 链路存在
时起作用，U3 关掉后对 USB2 无影响。

## 如果仍然复现

把下面三份日志留下来，就能判断是 hub 侧还是模组侧：

```sh
dmesg | grep -iE 'xhci|usb 2-|HC died|SuperSpeed' > /tmp/usb3.log
lsusb -t > /tmp/topo.log
cat /sys/bus/usb/devices/*/speed >> /tmp/topo.log
```

分两种情况看：

- **只插空 hub（不插模组）也掉**：问题在 CH634 的 SS 上行，考虑进一步
  降级到 Gen1 + 关 SSC，或检查 M.2 转接板的 SS 走线。
- **插上模组才掉**：问题在 RM520N 侧，再给 `2c7c:0800` 加 `USB_QUIRK_NO_LPM`
  试试，同时确认模组供电能撑住 5G 发射峰值。
