#!/bin/bash
# git commit の前に、ステージした JS/TS のファイルに、そのプロジェクトの eslint をかけ、error があれば止める。
# 目的: リポジトリにコミット前の lint が無くても、私のコミットでは書き忘れ（TSDoc など）を CI より前に止める。
# ファイルから上へたどって最初に見つかった node_modules/.bin/eslint のプロジェクトで、そのプロジェクトのファイルだけを lint する。
# ユーザーがこのコミットでは lint を省くと決めたときだけ、コマンドの末尾に「# eslint-skip」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'git commit' || exit 0
case "$cmd" in *"eslint-skip"*) exit 0 ;; esac

dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0

# ステージしたファイル（消したものは除く）を、eslint のあるプロジェクトごとに分ける。
report=""
while IFS= read -r project; do
  [ -z "$project" ] && continue
  files=$(git -C "$top" diff --cached --name-only --diff-filter=ACMR -- "$project" \
    | grep -E '\.(ts|tsx|js|jsx|mjs|cjs)$' | sed "s#^$project/##")
  [ -z "$files" ] && continue
  # 一部のファイルだけを見るので、ほかのファイルの「もう起きていない抑制」では落とさない（全体は pnpm lint と CI で見る）。
  out=$(cd "$top/$project" && printf '%s\n' "$files" | xargs ./node_modules/.bin/eslint --pass-on-unpruned-suppressions 2>&1)
  if [ $? -ne 0 ]; then
    report="${report}
[$project]
$(printf '%s\n' "$out" | grep -vE '^\s*$' | head -30)"
  fi
done < <(git -C "$top" diff --cached --name-only --diff-filter=ACMR \
  | while IFS= read -r f; do
      d=$(dirname "$f")
      while [ "$d" != "." ] && [ ! -x "$top/$d/node_modules/.bin/eslint" ]; do d=$(dirname "$d"); done
      [ -x "$top/$d/node_modules/.bin/eslint" ] && [ "$d" != "." ] && printf '%s\n' "$d"
    done | sort -u)

[ -z "$report" ] && exit 0

reason="コミットの前に止めました。ステージしたファイルの eslint に error があります。${report}
error を直してからコミットし直してください（TSDoc の書き忘れなら、TSDoc を書いて直す。記録を増やして黙らせない）。ユーザーがこのコミットでは lint を省くと決めたときだけ、コマンドの末尾に「# eslint-skip」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
