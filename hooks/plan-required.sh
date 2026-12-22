#!/bin/bash
# 計画メモの「作るもの」「外から見える形」「この PR に入れないもの」が埋まるまで、リポジトリのコードの編集を止める。
# 目的: 外から見える形を決めないまま作り始め、PR が大きくなり、ユーザーが説明できない形が積み上がるのを防ぐ。
# 計画メモ: ~/.claude/plans/<リポジトリ名>/<ブランチ名>.md（pr-plan スキルで作る）
# 止めないもの（Markdown・docs/・既定のブランチの上・plan-skip など）は lib/plan-target.sh で決める（scope-check.sh と同じ判断）。
input=$(cat)
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty')
. ~/.claude/hooks/lib/plan-target.sh
plan_target "$file" || exit 0

if [ -f "$memo" ]; then
  # 3つの欄に、テンプレートの <...> 以外の中身があるかを見る。
  missing=$(awk '
    function check(name) { if (!(name in seen)) seen[name] = 0 }
    /^## この PR で作るもの/ { sec = "作るもの"; check(sec); next }
    /^## 外から見える形/ { sec = "外から見える形"; check(sec); next }
    /^## この PR に入れないもの/ { sec = "この PR に入れないもの"; check(sec); next }
    /^## / { sec = ""; next }
    sec != "" {
      line = $0
      sub(/^[-*][[:space:]]*[^:：]*[:：][[:space:]]*/, "", line)
      gsub(/<[^>]*>/, "", line)
      gsub(/[[:space:]]/, "", line)
      if (line != "" && line !~ /^[-*]$/) seen[sec] = 1
    }
    END {
      split("作るもの,外から見える形,この PR に入れないもの", names, ",")
      out = ""
      for (i = 1; i <= 3; i++) if (!seen[names[i]]) out = out (out == "" ? "" : "・") names[i]
      print out
    }
  ' "$memo")
  [ -z "$missing" ] && exit 0
else
  missing="作るもの・外から見える形・この PR に入れないもの"
fi

reason="コードの編集を止めました。ブランチ ${branch} の計画メモ ${memo} で、「${missing}」が埋まっていません。pr-plan スキルでユーザーと計画メモを埋めてから、編集し直してください。ユーザーがこのブランチは計画なしでよいと決めたときだけ、計画メモに「plan-skip: <理由>」の行を書いてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
