#!/bin/bash
# 計画メモの「触ってよいファイル」に無いファイルの編集を止める。
# 目的: 途中で範囲が広がって PR が大きくなる（ついでの整理など）のを、広がった時点でユーザーが判断できるようにする（Agentic Engineering 6・15章）。
# 計画メモ: ~/.claude/plans/<リポジトリ名>/<ブランチ名>.md の「## 触ってよいファイル」欄。「- <リポジトリの根からのパスか glob>」を1行に1つ。
# 止めないもの（Markdown・docs/・既定のブランチの上・plan-skip など）は lib/plan-target.sh で決める（plan-required.sh と同じ判断）。
#   計画メモにこの欄が無いブランチ（欄を足す前に作った計画メモ）も止めない。
input=$(cat)
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty')
. ~/.claude/hooks/lib/plan-target.sh
plan_target "$file" || exit 0
followups="$plans_dir/${branch//\//-}.followups.md"
[ -f "$memo" ] || exit 0
grep -q '^## 触ってよいファイル' "$memo" || exit 0

result=$(python3 - "$memo" "$rel" <<'EOF'
import fnmatch, re, sys
memo, rel = sys.argv[1], sys.argv[2]
patterns, inside = [], False
for line in open(memo, encoding="utf-8"):
    if line.startswith("## "):
        inside = line.startswith("## 触ってよいファイル")
        continue
    m = re.match(r"^\s*[-*]\s+\x60?([^\x60<>\s]+)\x60?", line) if inside else None
    if m:
        patterns.append(m.group(1))
if not patterns:
    print("EMPTY")
elif not any(fnmatch.fnmatch(rel, p) or rel == p for p in patterns):
    print("OUT")
EOF
)
[ -z "$result" ] && exit 0

if [ "$result" = "EMPTY" ]; then
  reason="コードの編集を止めました。計画メモ ${memo} の「触ってよいファイル」が空です。この PR で触るファイル（パスか glob）を並べて、ユーザーと合意してから編集し直してください。並べられないなら、PR が大きすぎる合図なので、分けられないかをユーザーと相談してください。"
else
  reason="コードの編集を止めました。${rel} は、計画メモ ${memo} の「触ってよいファイル」にありません。
- この PR に要る変更なら: 理由をユーザーに示し、合意してから計画メモの欄に足して、編集し直してください
- ついでの改善なら: ${followups} に1行で書き、別の PR に回してください"
fi
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
