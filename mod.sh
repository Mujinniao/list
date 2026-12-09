#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2; }

#####################
# 1. 下载源
#####################
sources=(
  "abp1.txt|https://raw.githubusercontent.com/217heidai/adblockfilters/main/rules/adblockdns.txt"
  "abp2.txt|https://raw.githubusercontent.com/217heidai/adblockfilters/main/rules/adblockfilters.txt"
  "abp3.txt|https://raw.githubusercontent.com/8680/GOODBYEADS/master/data/rules/adblock.txt"
  "abp4.txt|https://raw.githubusercontent.com/lingeringsound/adblock_auto/main/Rules/adblock_auto.txt"
  "adg1.txt|https://raw.githubusercontent.com/hululu1068/AdGuard-Rule/main/rule/all.txt"
)

download() {
  local out="$1" url="$2" n
  curl -fsSL --compressed --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 300 -o "$WORKDIR/$out" "$url"
  n=$(wc -l < "$WORKDIR/$out")
  if [ "$n" -lt 100 ]; then
    log "FAIL: $out 仅 $n 行 (<100)，中止"
    return 1
  fi
  log "downloaded $out: $n lines"
}

# 并行下载，全部成功才继续
pids=()
for entry in "${sources[@]}"; do
  download "${entry%%|*}" "${entry#*|}" &
  pids+=("$!")
done
dl_fail=0
for pid in "${pids[@]}"; do
  wait "$pid" || dl_fail=1
done
if [ "$dl_fail" -ne 0 ]; then
  log "FAIL: 有规则源下载失败，中止"
  exit 1
fi

#####################
# 2. 归一化（单遍 awk）
#####################
{
  for entry in "${sources[@]}"; do
    cat "$WORKDIR/${entry%%|*}"
  done
  if [ -f extra/add.txt ]; then
    cat extra/add.txt
  fi
} | awk -f lib/normalize.awk > "$WORKDIR/norm.tmp"

log "normalized: $(wc -l < "$WORKDIR/norm.tmp") rules"
LC_ALL=C sort -u "$WORKDIR/norm.tmp" > "$WORKDIR/norm.sorted"
log "sorted unique: $(wc -l < "$WORKDIR/norm.sorted") (sort 1/2)"

#####################
# 3+4. 白名单 + 父域消减 + $important 双写 + 残余分流（单 awk）
#####################
: > "$WORKDIR/domain.out"
: > "$WORKDIR/modify.out"

awk -v domainf="$WORKDIR/domain.out" -v modifyf="$WORKDIR/modify.out" -f lib/split.awk "$WORKDIR/norm.sorted"

#####################
# 5. 校验与输出
#####################
# 两个分组各自有序，merge 排序即可，避免全量排序
LC_ALL=C sort -u "$WORKDIR/domain.out" -o "$WORKDIR/domain.out"

domain_lines=$(wc -l < "$WORKDIR/domain.out")
modify_lines=$(wc -l < "$WORKDIR/modify.out")

min_domain=${MIN_DOMAIN_LINES:-50000}
if [ "$domain_lines" -lt "$min_domain" ]; then
  log "FAIL: domain.txt 仅 $domain_lines 行 (<$min_domain)，疑似上游剧变，中止"
  exit 1
fi

bad_domain=$(awk -f lib/validate-domain.awk "$WORKDIR/domain.out")
if [ "$bad_domain" -ne 0 ]; then
  log "FAIL: domain.txt 有 $bad_domain 行不符合域名格式，中止"
  exit 1
fi

LC_ALL=C sort -m -u "$WORKDIR/domain.out" "$WORKDIR/modify.out" > adall.txt.tmp
log "sort 2/2 done"

mv "$WORKDIR/domain.out" domain.txt.tmp
mv "$WORKDIR/modify.out" modify.txt.tmp

mv domain.txt.tmp domain.txt
mv modify.txt.tmp modify.txt
mv adall.txt.tmp adall.txt

rm -f white.txt
log "outputs: domain=$domain_lines modify=$modify_lines adall=$(wc -l < adall.txt)"
