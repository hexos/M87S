# OpenWrt M87X 自动构建（含 OpenClash + Passwall）

用 GitHub Actions 从**上游** [`openwrt/openwrt`](https://github.com/openwrt/openwrt.git) 源码编译
**Widora MangoPi M87X（MediaTek MT7987A）** 固件，蜂窝模组管理使用 **QModem**（FUjr/QModem），
并内置 **OpenClash**（vernesong/OpenClash）与 **Passwall**（Openwrt-Passwall）两个代理插件。

上游 OpenWrt 已有 MT7987 SoC 支持（`filogic` 子目标），但没有 M87X 这个设备。
本仓库自带 M87X 板级支持层（内核 DTS + 设备/镜像定义 + 预编译引导二进制），
在构建前注入到上游源码树。细节见 [docs/OPENWRT-PORTING.md](docs/OPENWRT-PORTING.md)。

---

## 内置代理插件

| 插件 | 来源 | 接入方式 |
| --- | --- | --- |
| OpenClash | `vernesong/OpenClash`（master） | 单包克隆到 `package/custom/luci-app-openclash`（`feeds/package-sources.conf`） |
| Passwall | `Openwrt-Passwall/openwrt-passwall`（main） | feed `passwall_luci` |
| Passwall 核心 | `Openwrt-Passwall/openwrt-passwall-packages`（main） | feed `passwall_packages` |

**为什么 Passwall 的两个 feed 必须置顶**：`./scripts/feeds install` 按 `feeds.conf.default`
顺序处理，同名包先出现者优先。官方 `packages` feed 里的 `xray-core`、`sing-box`、
`chinadns-ng`、`dns2socks`、`microsocks`、`tcping`、`geoview` 等版本过时，Passwall
需要它自己 feed 里的版本。因此它们写在 `feeds/priority.feeds`，由 `scripts/add-feeds.sh`
插到 `feeds.conf.default` **最前面**。

已开启的 Passwall 组件（`profiles/m87x/packages.txt`）：
Nftables 透明代理、Xray、Sing-Box、Shadowsocks-Rust(slocal)、ShadowsocksR-libev、
Simple-Obfs、Geoview、Hysteria、V2ray-Geodata。
`dnsmasq-full` 已启用并禁用基础版 `dnsmasq`（兼容 ipset/nftset）。

代理核心的实际二进制（clash / xray / sing-box 内核）可在插件界面内在线更新，
不占用构建时间；固件内只预置 Passwall 的核心包。

---

## 快速使用

1. Fork / 推送本仓库到你的 GitHub。
2. Actions → **编译 OpenWrt M87X 固件** → Run workflow。
3. 保持默认（`openwrt_ref=main`，`profile=m87x`）即可。
4. 编译完成后在 Actions 运行页下载 artifact，`targets/mediatek/filogic/` 下是
   `openwrt-mediatek-filogic-widora_mangopi-m87x-squashfs-sdcard.img.gz`。

刷写：balenaEtcher / Rufus / `dd` 写入 TF 卡，插入 M87X 上电。
默认 root 密码：`password`。LAN = RTL8221 2.5G 口（eth0），WAN = 内置 PHY 2.5G 口（eth1）。

带私人配置仓库的入口是 **编译 OpenWrt M87X 固件（支持私人配置仓库）**，参数完全一致。

### 工作流输入

| 输入 | 默认 | 说明 |
| --- | --- | --- |
| `openwrt_ref` | `main` | 分支 / 标签 / 提交 |
| `profile` | `m87x` | 编译配置方案，对应 `profiles/<profile>/` |
| `custom_config_repo` | 空 | 私人配置仓库 URL；留空只用本地 overlay |
| `custom_config_branch` | `main` | 私人仓库分支 / 标签 |
| `custom_config_required` | `false` | 私人仓库拉取失败是否终止构建 |
| `extra_feeds` | 空 | 追加 feeds，每行一个 `src-git ...` |
| `extra_packages` | 空 | 追加软件包；`-包名` 表示禁用 |
| `extra_config` | 空 | 追加原始 `.config` 行 |
| `upload_packages` | `false` | 是否把 `bin/packages` 一起归档 |
| `verbose_fallback` | `true` | 失败后用 `make -j1 V=s` 重试一次 |
| `enable_bbrv3` | `true` | 注入内置 BBRv3 补丁；关掉就用上游 BBR v1 |

---

## 目录结构

```text
.github/workflows/
  build-openwrt.yml                     # 主构建（dispatch + workflow_call）
  build-openwrt-with-private-config.yml # 私人配置入口包装
  validate.yml                          # bash -n / shellcheck / 回归测试
board/m87x/
  kernel/base/dts/
    mt7987a-widora-mangopi-m87x.dts     # 内核 DTS（从 vendor 固件 DTB 还原并适配主线）
  mediatek-filogic-device.mk            # 追加到 image/filogic.mk 的设备/镜像定义
  prebuilt/
    mt7987-sdmmc-comb-bl2.img           # 已验证可启动的 BL2（SD 卡）
    mt7987_m87x-u-boot.fip              # 已验证可启动的 BL31+U-Boot FIP
configs/custom.config                   # 原始 Kconfig 覆盖区（QModem 厂商 QMI 驱动）
feeds/
  third-party.feeds                     # QModem feed
  package-sources.conf                  # argon 主题等单包源码
files/                                  # rootfs overlay（board.d 网络、root 密码等）
profiles/m87x/
  target.config                         # 目标平台 / 文件系统 / 镜像选项
  packages.txt                          # 软件包清单
scripts/                                # feeds / 包 / 补丁 / overlay / 板级支持
patches/kernel/                         # BBRv3、USB serial 等内核补丁
tests/                                  # 回归测试
docs/                                   # 移植说明
```

## 构建流程（工作流步骤）

1. 拉取本仓库 → 解析 `openwrt_ref` → 释放磁盘 → 装编译依赖
2. `git init` + `git fetch --depth=1` 上游 OpenWrt，检出对应提交
3. 打印内核信息（`KERNEL_PATCHVER` + `LINUX_VERSION`）
4. 恢复 `dl/` 与 ccache 缓存
5. `add-feeds.sh` 合并 feeds → `feeds update/install -a` → `prepare-packages.sh` → 编译优化
6. **`apply-board-support.sh` 注入 M87X 板级支持**（DTS + 设备定义 + 预编译引导二进制）
7. 注入内核补丁（BBRv3 + generic hack）→ 计算 BBRv3 实际生效状态
8. 放置 overlay（本地 `files/` 优先，其次私人配置仓库）
9. 生成 `.config` → `make defconfig` → **配置审计**（设备符号 / 必需包 / 禁用包）
10. **内核预检（尽力而为）**：`make target/linux/prepare` + `check-dts-labels.sh`
11. `make download` → `make -j$(nproc)`（失败可 `-j1 V=s` 重试）
12. 对比编译前后 BBR 版本 → 收集产物 → 上传 artifact

## 已知缺口 / 说明

- **U-Boot 使用预编译 BL2/FIP**：上游 `uboot-mediatek` 暂无 M87X 板级支持，
  本仓库直接复用 vendor 固件中已验证可启动的引导二进制，不触发 U-Boot 源码编译。
- M87X 无板载 Wi-Fi（Wi-Fi 走 M.2 卡），固件默认不带 Wi-Fi 驱动。
- QModem 默认启用厂商 QMI 驱动（Quectel RM520N 等实测更稳），见 `configs/custom.config`。
- **ttyd 用官方静态二进制覆盖**：固件里的 `libwebsockets` 把事件库编成运行时插件
  （`LWS_WITH_EVLIB_PLUGINS=ON`）且开启了 `LWS_WITH_EXTERNAL_POLL`，ttyd 1.7.x 拿不到
  libuv 循环时会静默退出（退出码 0、7681 不监听、日志为空），LuCI 终端因此打不开。
  构建时由 `scripts/fetch-ttyd-prebuilt.sh` 把官方静态 ttyd 放进 overlay 覆盖包内二进制，
  详见 [docs/TTYD-STATIC.md](docs/TTYD-STATIC.md)。
- **USB3 依赖 NO_LPM quirk**：板载 WCH CH634 hub 的 SuperSpeed 上行在
  U1/U2 下会掉线并拖死 xHCI，因此默认启用 U3 端口，同时用
  `files/etc/modules.d/20-usb-core` 里的 `usbcore autosuspend=-1` 和
  `USB_QUIRK_NO_LPM`（`1a86:80a0/80a1`）压住。详见 [docs/USB3-CH634.md](docs/USB3-CH634.md)。

## 来源与许可

- 板级 DTS 从 Widora MangoPi M87X vendor 固件中的 DTB 反编译还原（GPL-2.0 OR MIT）。
- 预编译 BL2/FIP 提取自同款 vendor 固件，仅用于让主线内核能直接启动，属固件再分发。
- 第三方软件包来自各自上游仓库（见 `feeds/package-sources.conf` / `feeds/third-party.feeds`）。
