#!/usr/bin/env bash

# 把官方静态编译的 ttyd 注入 rootfs overlay，覆盖软件包里的动态链接版本。
#
# 为什么需要：
#   固件里的 libwebsockets 在 Unix 上默认把事件库编成运行时插件
#   （LWS_WITH_EVLIB_PLUGINS=ON），libuv 并不链接进 libwebsockets.so。
#   ttyd 1.7.x 用 LWS_SERVER_OPTION_LIBUV 让 lws 接管它自己的 uv 循环；
#   一旦 lws 拿不到 libuv，就不会接手事件循环，ttyd 的 uv_run() 立刻返回，
#   main() 走到结尾 return 0 —— 表现是"启动后静默退出、退出码 0、7681 不监听"，
#   LuCI 的 服务 → 终端 页面因此打不开（而且日志里一个字都没有）。
#   官方静态产物内置 libwebsockets + libuv，不依赖系统 lws，行为确定。
#
# 注意：
#   本脚本必须在 stage-overlay.sh / prepare-overlay.sh 之后执行，
#   否则 repo 的 files/ 会被重新 rsync 覆盖。
#
# 环境变量：
#   TTYD_PREBUILT_VERSION    默认 1.7.7
#   TTYD_PREBUILT_SHA256     默认内置（1.7.7 官方 ttyd.aarch64 的哈希）
#   TTYD_PREBUILT_URL        下载地址或本地路径，默认取 GitHub Releases
#   TTYD_PREBUILT_CACHE_DIR  下载缓存目录，默认 $PROJECT_DIR/.cache/ttyd
#   TTYD_PREBUILT_DISABLE    置 1 时跳过注入
#   TTYD_PREBUILT_SKIP_ELF_CHECK 置 1 时跳过 ELF 架构校验（仅供测试用）
#
# 用法: fetch-ttyd-prebuilt.sh <openwrt-dir>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/common.sh"

OPENWRT_DIR="${1:-${OPENWRT_DIR:-}}"
[ -n "$OPENWRT_DIR" ] || die "用法: $0 <openwrt-dir>"
need_dir "$OPENWRT_DIR"

PROJECT_DIR="${PROJECT_DIR:-$(project_dir)}"

VERSION="${TTYD_PREBUILT_VERSION:-1.7.7}"
SHA256="${TTYD_PREBUILT_SHA256:-b38acadd89d1d396a0f5649aa52c539edbad07f4bc7348b27b4f4b7219dd4165}"
CACHE_DIR="${TTYD_PREBUILT_CACHE_DIR:-$PROJECT_DIR/.cache/ttyd}"
ASSET="ttyd.aarch64"
URL="${TTYD_PREBUILT_URL:-https://github.com/tsl0922/ttyd/releases/download/${VERSION}/${ASSET}}"
DEST_DIR="$OPENWRT_DIR/files/usr/bin"

if [ "${TTYD_PREBUILT_DISABLE:-0}" = "1" ]; then
  warn "TTYD_PREBUILT_DISABLE=1，跳过 ttyd 静态二进制注入"
  exit 0
fi

file_sha256() {
  local path="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$path" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$path" | cut -d' ' -f1
  else
    die "缺少 sha256sum / shasum，无法校验下载文件"
  fi
}

fetch() {
  local url="$1"
  local out="$2"

  case "$url" in
    http://*|https://*)
      if command -v curl >/dev/null 2>&1; then
        curl -fL --no-progress-meter --retry 3 --retry-delay 2 --connect-timeout 20 -o "$out" "$url"
      elif command -v wget >/dev/null 2>&1; then
        wget -O "$out" "$url"
      else
        die "缺少 curl / wget，无法下载 $url"
      fi
      ;;
    *)
      [ -f "$url" ] || die "本地文件不存在: $url"
      cp "$url" "$out"
      ;;
  esac
}

verify_elf() {
  local path="$1"

  if [ "${TTYD_PREBUILT_SKIP_ELF_CHECK:-0}" = "1" ]; then
    return 0
  fi

  command -v file >/dev/null 2>&1 || {
    warn "缺少 file 命令，跳过 ELF 架构校验"
    return 0
  }

  local info
  info="$(file -b "$path")"
  case "$info" in
    *ELF*aarch64*) ;;
    *) die "下载的文件不是 aarch64 ELF: $info" ;;
  esac
  [[ "$info" == *statically\ linked* ]] \
    || warn "该 ttyd 不是静态链接，可能与固件 libwebsockets 冲突: $info"
}

mkdir -p "$CACHE_DIR"
ASSET_PATH="$CACHE_DIR/ttyd-${VERSION}.aarch64"

if [ -f "$ASSET_PATH" ] && [ "$(file_sha256 "$ASSET_PATH")" = "$SHA256" ]; then
  log "复用已缓存的 ttyd ${VERSION}: ${ASSET_PATH#"$PROJECT_DIR"/}"
else
  log "下载 ttyd ${VERSION} 官方静态产物: $URL"
  rm -f "$ASSET_PATH"
  fetch "$URL" "$ASSET_PATH"
fi

actual="$(file_sha256 "$ASSET_PATH")"
[ "$actual" = "$SHA256" ] \
  || die "ttyd 校验和不匹配：期望 $SHA256，实际 $actual（版本或产物被替换？）"
verify_elf "$ASSET_PATH"

mkdir -p "$DEST_DIR"
install -m 0755 "$ASSET_PATH" "$DEST_DIR/ttyd"
log "已放入 overlay: files/usr/bin/ttyd（ttyd ${VERSION}，覆盖软件包中的动态版本）"
