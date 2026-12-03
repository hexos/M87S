# local-packages

本目录用于放置需要直接复制进 OpenWrt `package/local/` 的软件包源码
（每个子目录需含 Makefile）。当前 M87X 无需额外本地软件包：

- 蜂窝模组管理使用 QModem feed（见 `feeds/third-party.feeds`）；
- 主题使用 `feeds/package-sources.conf` 直接克隆到 `package/custom`；
- 引导二进制（BL2/FIP）走 `board/m87x/prebuilt/`，由 `apply-board-support.sh` 放置。
