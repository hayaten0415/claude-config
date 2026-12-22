#!/bin/bash
# git commit の前に、ステージした TS/TSX のファイルで、useEffect の乱用の warning が HEAD より増えていたら止める。
# 対象のルール: react-you-might-not-need-an-effect/*、react-hooks/set-state-in-effect（どちらもリポジトリでは warning なので CI は落ちない）。
# 目的: 既存コードの effect の書き方を真似して、要らない effect を増やさない。
# 既存の warning は止めない（増えたときだけ止める）。
# ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# effect-ok」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'git commit' || exit 0
case "$cmd" in *"effect-ok"*) exit 0 ;; esac

dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0

report=""
while IFS= read -r project; do
  [ -z "$project" ] && continue
  files=$(git -C "$top" diff --cached --name-only --diff-filter=ACMR -- "$project" | grep -E '\.(ts|tsx)$')
  [ -z "$files" ] && continue
  out=$(printf '%s\n' "$files" | xargs node ~/.claude/hooks/effect-count.mjs "$top" "$project" 2>&1)
  [ -n "$out" ] && report="${report}
${out}"
done < <(git -C "$top" diff --cached --name-only --diff-filter=ACMR \
  | while IFS= read -r f; do
      d=$(dirname "$f")
      while [ "$d" != "." ] && [ ! -x "$top/$d/node_modules/.bin/eslint" ]; do d=$(dirname "$d"); done
      [ -x "$top/$d/node_modules/.bin/eslint" ] && [ "$d" != "." ] && printf '%s\n' "$d"
    done | sort -u)

[ -z "$report" ] && exit 0

reason="コミットの前に止めました。useEffect の乱用の warning が、コミット前より増えています。${report}
effect を使わずに書けないかを見直してください（描画中に計算する、イベントの処理の中で state を変える、key で作り直す など。https://react.dev/learn/you-might-not-need-an-effect ）。既存コードの書き方は理由になりません。ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# effect-ok」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
