#!/bin/bash
# gh pr create / gh pr ready を、ユーザーが自分の言葉で変更を説明するまで止める。
# 目的: AI が出したコードを、理解しないまま PR にしない（理解の負債をためない）。
# 見るもの: 計画メモ ~/.claude/plans/<リポジトリ名>/<ブランチ名>.md の「自分の言葉での説明」欄の5項目が、すべて埋まっているか。
# ユーザーがこの PR では説明を省くと決めたときだけ、コマンドの末尾に「# explain-skip」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'gh pr (create|ready)' || exit 0
case "$cmd" in *"explain-skip"*) exit 0 ;; esac

# 先頭の cd 先をリポジトリとみなす。無ければセッションの作業ディレクトリ。
dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
[ -z "$dir" ] && exit 0
git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || exit 0

branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)
[ -z "$branch" ] || [ "$branch" = "HEAD" ] && exit 0
common=$(cd "$dir" && cd "$(git rev-parse --git-common-dir)" && pwd)
repo=$(basename "$(dirname "$common")")
memo="$HOME/.claude/plans/$repo/${branch//\//-}.md"

filled=0
if [ -f "$memo" ]; then
  filled=$(awk '
    /^## 自分の言葉での説明/ { inside = 1; next }
    /^## / { inside = 0 }
    inside && /^- [^:：]+[:：][[:space:]]*[^[:space:]]/ { n++ }
    END { print n + 0 }
  ' "$memo")
fi
[ "$filled" -ge 5 ] && exit 0

reason="PR の作成（またはレビューへの提出）を止めました。計画メモ ${memo} の「自分の言葉での説明」が埋まっていません（${filled}/5）。explain-back スキルで、ユーザーに差分を見ずに5項目（何をするか・なぜこの方法か・何が壊れうるか・採らなかった案・本番で何を確かめるか）を書いてもらい、差分と突き合わせてから実行し直してください。ユーザーがこの PR では説明を省くと決めたときだけ、コマンドの末尾に「# explain-skip」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
