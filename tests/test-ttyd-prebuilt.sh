#!/usr/bin/env bash

# fetch-ttyd-prebuilt.sh 回归测试：不联网，用本地文件冒充下载产物。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
FETCH="$ROOT_DIR/scripts/fetch-ttyd-prebuilt.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp" 2>/dev/null || true' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# 1) 开关关闭时不写入任何文件
mkdir -p "$tmp/owrt-1"
TTYD_PREBUILT_DISABLE=1 bash "$FETCH" "$tmp/owrt-1" >/dev/null
[ ! -e "$tmp/owrt-1/files/usr/bin/ttyd" ] || fail "TTYD_PREBUILT_DISABLE=1 仍写入了 overlay"

# 2) 校验和不匹配必须失败
printf 'not-a-real-binary\n' > "$tmp/fake-ttyd"
mkdir -p "$tmp/owrt-2"
if TTYD_PREBUILT_URL="$tmp/fake-ttyd" \
   TTYD_PREBUILT_SHA256=0000000000000000000000000000000000000000000000000000000000000000 \
   TTYD_PREBUILT_CACHE_DIR="$tmp/cache-2" \
   bash "$FETCH" "$tmp/owrt-2" >/dev/null 2>&1; then
  fail "校验和不匹配时脚本却成功了"
fi
[ ! -e "$tmp/owrt-2/files/usr/bin/ttyd" ] || fail "校验失败仍写入了 overlay"

# 3) 哈希正确时安装到 files/usr/bin 并带可执行权限
sha="$(sha256_of "$tmp/fake-ttyd")"
mkdir -p "$tmp/owrt-3"
TTYD_PREBUILT_URL="$tmp/fake-ttyd" \
TTYD_PREBUILT_SHA256="$sha" \
TTYD_PREBUILT_CACHE_DIR="$tmp/cache-3" \
TTYD_PREBUILT_SKIP_ELF_CHECK=1 \
  bash "$FETCH" "$tmp/owrt-3" >/dev/null
[ -f "$tmp/owrt-3/files/usr/bin/ttyd" ] || fail "未安装到 files/usr/bin/ttyd"

# Windows 上的 MSYS/Cygwin 没有真正的可执行位，只在类 Unix 环境校验
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) ;;
  *) [ -x "$tmp/owrt-3/files/usr/bin/ttyd" ] || fail "overlay 中的 ttyd 没有可执行权限" ;;
esac

# 4) 第二次执行复用缓存且结果一致
TTYD_PREBUILT_URL="$tmp/fake-ttyd" \
TTYD_PREBUILT_SHA256="$sha" \
TTYD_PREBUILT_CACHE_DIR="$tmp/cache-3" \
TTYD_PREBUILT_SKIP_ELF_CHECK=1 \
  bash "$FETCH" "$tmp/owrt-3" >/dev/null
cmp -s "$tmp/fake-ttyd" "$tmp/owrt-3/files/usr/bin/ttyd" || fail "缓存复用的安装结果不一致"

printf 'OK: ttyd 静态二进制注入测试通过\n'
