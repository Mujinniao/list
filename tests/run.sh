#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

run_with() {
  local bin="$1" name="$2" dir="$tmp/$2"
  mkdir -p "$dir"
  "$bin" -f lib/normalize.awk tests/fixtures/input.txt 2>/dev/null | sort -u > "$dir/norm.sorted"
  : > "$dir/domain"
  : > "$dir/modify"
  "$bin" -v domainf="$dir/domain" -v modifyf="$dir/modify" -f lib/split.awk "$dir/norm.sorted" 2>/dev/null
  sort -u "$dir/domain" > "$dir/domain.sorted"

  diff -u tests/fixtures/expected.domain.txt "$dir/domain.sorted"
  diff -u tests/fixtures/expected.modify.txt "$dir/modify"

  bad=$("$bin" -f lib/validate-domain.awk "$dir/domain.sorted")
  if [ "$bad" -ne 0 ]; then
    echo "FAIL: $bad invalid domain line(s) in $name" >&2
    exit 1
  fi
  echo "ok: $name"
}

run_with awk awk
command -v gawk >/dev/null 2>&1 && run_with gawk gawk
command -v mawk >/dev/null 2>&1 && run_with mawk mawk

# 契约：domain.txt 混合格式必须与下游 mod 解析器一致（见 README「与 mod 的契约」）
bad_contract=$(awk -f lib/validate-domain.awk tests/fixtures/contract-domain.txt)
if [ "$bad_contract" -ne 0 ]; then
  echo "FAIL: contract fixture has $bad_contract invalid line(s)" >&2
  exit 1
fi
echo "ok: contract"

echo "all tests passed"
