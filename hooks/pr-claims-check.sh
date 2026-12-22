#!/bin/bash
# gh pr create / gh pr ready の前に、PR 本文の主張を verify-claims スキルで確かめたかを見る。
# 戻しにくい変更（計画メモの「影響範囲と戻しやすさ」の表に 1-way の行がある）を含む PR だけ止め、
# すぐ戻せる変更だけの PR では警告だけ出す（確かめに数分かかり、2-way door には重すぎるため）。
# 目的: 本文に書いた主張と実際の動きのずれを、レビューより前に見つける（書いた側と切り離した subagent が確かめる）。
# 見るもの: ~/.claude/plans/<リポジトリ名>/<ブランチ名>.claims.md があり、
#   1行目の HEAD が今の HEAD と同じで（確かめたあとにコミットしていない）、
#   判定に「根拠なし」「反証」が無いこと。
# ユーザーがこの PR では省くと決めたときだけ、コマンドの末尾に「# claims-skip」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'gh pr (create|ready)' || exit 0
case "$cmd" in *"claims-skip"*) exit 0 ;; esac

dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
[ -z "$dir" ] && exit 0
git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || exit 0

branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)
[ -z "$branch" ] || [ "$branch" = "HEAD" ] && exit 0
common=$(cd "$dir" && cd "$(git rev-parse --git-common-dir)" && pwd)
repo=$(basename "$(dirname "$common")")
claims="$HOME/.claude/plans/$repo/${branch//\//-}.claims.md"
memo="$HOME/.claude/plans/$repo/${branch//\//-}.md"
one_way=0
if [ -f "$memo" ]; then
  one_way=$(awk '
    /^## 影響範囲と戻しやすさ/ { inside = 1; next }
    /^## / { inside = 0 }
    inside && /\|[[:space:]]*1-way[^|]*\|[[:space:]]*$/ { n++ }
    END { print n + 0 }
  ' "$memo")
fi
head=$(git -C "$dir" rev-parse HEAD)

problem=""
if [ ! -f "$claims" ]; then
  problem="主張を確かめた結果 ${claims} がありません。"
else
  checked=$(sed -nE '1s/^HEAD:[[:space:]]*([0-9a-f]+).*/\1/p' "$claims")
  if [ "$checked" != "$head" ]; then
    problem="確かめたあとにコミットしています（確かめた HEAD: ${checked:-不明}、今の HEAD: ${head}）。"
  else
    bad=$(grep -E '^\|.*\|[[:space:]]*(根拠なし|反証)[[:space:]]*\|' "$claims" | head -10)
    [ -n "$bad" ] && problem="根拠の無い主張か、実際の動きと違う主張が残っています。
${bad}"
  fi
fi
[ -z "$problem" ] && exit 0

if [ "$one_way" -eq 0 ]; then
  jq -n --arg m "【警告】PR 本文の主張を確かめていません（すぐ戻せる変更だけの PR なので止めません）。${problem}" '{systemMessage: $m}'
  exit 0
fi

reason="PR の作成（またはレビューへの提出）を止めました。この PR には戻しにくい変更（1-way door）があります。${problem}
verify-claims スキルで、PR 本文の主張を実装の会話を見ていない subagent に確かめさせ、「根拠なし」「反証」が無くなるまで本文かコードを直してください。ユーザーがこの PR では省くと決めたときだけ、コマンドの末尾に「# claims-skip」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
