#!/bin/bash
# hook の記録（~/.claude/hook-log/hooks.jsonl）を、hook ごとに集計して見せる。月に1回の見直しで使う。
# 使い方: hook-report.sh [日数（既定 30）]
days="${1:-30}"
log="$HOME/.claude/hook-log/hooks.jsonl"
[ -f "$log" ] || { echo "記録がまだありません: $log"; exit 0; }
since=$(date -u -v-"${days}"d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "-${days} days" +%Y-%m-%dT%H:%M:%SZ)

echo "直近 ${days} 日（${since} 以降）"
echo
jq -rs --arg since "$since" '
  map(select(.ts >= $since))
  | group_by(.hook)
  | (["hook", "呼ばれた", "止めた", "知らせた", "警告", "抜け道", "エラー"] | @tsv),
    (.[] | [ .[0].hook, length,
             (map(select(.result == "deny")) | length),
             (map(select(.result == "notify")) | length),
             (map(select(.result == "warn")) | length),
             (map(select(.escape != "")) | length),
             (map(select(.result == "error")) | length) ] | @tsv)
' "$log" | column -t -s $'\t'
echo
echo "見直しの目安: 一度も止めていない hook は要るかを見る。抜け道が多い hook は、決まりか判定が合っていない。エラーがある hook は壊れている。"
