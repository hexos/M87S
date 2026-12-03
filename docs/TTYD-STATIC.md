# ttyd 静态二进制（规避 libwebsockets / libuv 缺陷）

## 现象

刷入固件后，LuCI 的 **服务 → 终端**（`/cgi-bin/luci/admin/services/ttyd`）打不开终端；
`root` 登录后 `netstat -lnt` 里没有 7681，`/etc/init.d/ttyd restart` 也不报任何错。

## 排查

| 检查 | 结果 |
| --- | --- |
| procd 中的实例 | `running: false`、`exit_code: 0`，`incarnation` 一直递增 |
| 手动 `/usr/bin/ttyd -W -p 7681 /bin/login` | 100ms 内退出，**退出码 0**，加 `-d 7` 也毫无输出 |
| 端口可绑定 | 正常（同机 uhttpd 另起 7777 能 LISTEN） |
| `ldd /usr/lib/libwebsockets.so.23` | 没有 libuv，`strings` 里也没有 `lws_uv_*` |
| `/usr/lib/libwebsockets-evlib_uv.so` | 存在（libuv 支持被编成运行时插件） |

结论：`libwebsockets-full` 在 Unix 上默认 `LWS_WITH_EVLIB_PLUGINS=ON`
（见 lws `CMakeLists.txt`："since v4.1, on unix platforms default is build any event libs
as runtime plugins"），libuv 由插件在运行时注入，不在主库里。OpenWrt 的
libwebsockets 又开了 `LWS_WITH_EXTERNAL_POLL=ON`，自身不再跑 poll 循环。
ttyd 1.7.x 的做法是设 `LWS_SERVER_OPTION_LIBUV` 并直接 `uv_run()` 自己的循环；
一旦 lws 没能接管这个循环，`uv_run()` 立刻返回，`main()` 走到结尾 `return 0` ——
于是"静默退出、退出码 0"，且该 lws 构建把日志裁掉了，系统日志里一个字都没有。

## 当前修复

构建时用 **ttyd 官方静态产物**（`ttyd.aarch64`，版本 1.7.7）覆盖软件包里的动态版本：

```
scripts/fetch-ttyd-prebuilt.sh "$OPENWRT_DIR"     # 由构建工作流在 overlay 阶段之后调用
        ↓
$OPENWRT_DIR/files/usr/bin/ttyd                   # overlay 优先级高于软件包，最终写入镜像
```

- 版本与 SHA-256 固定在脚本里，下载后校验哈希与 `aarch64 ELF` 架构，不匹配直接失败。
- 缓存目录 `$PROJECT_DIR/.cache/ttyd`，重复构建不会重复下载。
- 想临时关掉：`TTYD_PREBUILT_DISABLE=1`。
- 必须在 `prepare-overlay.sh` **之后**执行，否则 repo 的 `files/` 会被重新 rsync 覆盖。

实测：替换后 `running: true`、7681 LISTEN、WebSocket 握手返回 `101 Switching Protocols`。

## 什么时候可以去掉

上游把 `libwebsockets-full` 的事件库改成静态链接（`LWS_WITH_EVLIB_PLUGINS=OFF`）之后，
包里的 ttyd 就能正常拿到 libuv 循环。届时的做法：

1. 确认 `ldd /usr/lib/libwebsockets.so.23 | grep libuv` 有输出；
2. 删除构建工作流里的"注入 ttyd 静态二进制"步骤，或设 `TTYD_PREBUILT_DISABLE=1`；
3. 观察 `ubus call service list '{"name":"ttyd"}'` 中 `running` 是否为 `true`。

## 附：这类故障的通用判据

服务 `running: false` + `exit_code: 0` + 日志为空，通常不是"启动失败"，
而是程序正常跑完退出了。先怀疑事件循环 / 主循环没有真正建立，
而不是去查配置、端口或权限。
