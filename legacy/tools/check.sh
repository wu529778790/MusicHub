#!/usr/bin/env bash
# MusicHub 本地回归门禁（Linux/macOS；Windows 用 tools/check.ps1）
#   用法：bash tools/check.sh [leno可执行文件路径]
set -u
repo="$(cd "$(dirname "$0")/.." && pwd)"
leno="${1:-}"
if [ -z "$leno" ]; then
  for c in ../Leno/build/leno ../Leno/build/leno.exe "$(command -v leno 2>/dev/null)"; do
    if [ -n "$c" ] && [ -x "$c" ]; then leno="$c"; break; fi
  done
fi
if [ -z "$leno" ] || [ ! -x "$leno" ]; then
  echo "[check] FAIL: 找不到 leno 可执行文件，请把路径作为第一个参数传入" >&2
  exit 1
fi
echo "[check] leno = $leno"
cd "$repo" || exit 1
failed=0
for f in *.leno; do
  if ! out=$("$leno" --check "$f" 2>&1); then
    echo "[check] FAIL --check $f" >&2
    echo "$out" | tail -6 >&2
    failed=$((failed + 1))
  fi
done
for t in test/*.leno; do
  if ! out=$(timeout 90 "$leno" "$t" 2>&1); then
    echo "[check] FAIL $t" >&2
    echo "$out" | tail -8 >&2
    failed=$((failed + 1))
  fi
done
if [ "$failed" -ne 0 ]; then
  echo "[check] 失败 $failed 项" >&2
  exit 1
fi
echo "[check] 全部通过"
