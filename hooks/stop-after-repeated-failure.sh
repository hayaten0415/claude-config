#!/bin/bash
# テスト・lint・型チェックのコマンドが、同じコマンドで3回続けて失敗したら、直し続けるのを止めてユーザーに返させる。
# 目的: 当てずっぽうの修正を重ねて差分が膨らみ、時間とトークンを使い、ユーザーの理解が追いつかなくなるのを防ぐ。
#   打ち切りをエージェントの判断に任せず、実行環境の側で数える（Agentic Engineering 9・12章）。
# 登録先: PostToolUse（成功）と PostToolUseFailure（失敗）の Bash。成功したら数え直す。
input=$(cat)
event=$(printf '%s' "$input" | jq -r '.hook_event_name // empty')
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
session=$(printf '%s' "$input" | jq -r '.session_id // "unknown"')

# 先頭の cd ... && を除いて、同じコマンドかどうかを比べる。
key=$(printf '%s' "$cmd" | sed -E 's/^[[:space:]]*cd[[:space:]]+[^&;]+(&&|;)[[:space:]]*//' | head -c 300)
printf '%s' "$key" | grep -qE '(vitest|jest|pytest|pnpm (test|lint|coverage)|pnpm exec (eslint|tsc|vitest|prettier)|(^|[[:space:]/])tsc([[:space:]]|$)|eslint|make (test|lint|check|ci)|ruff|mypy|pyright)' || exit 0

state="${TMPDIR:-/tmp}/claude-repeated-failure-${session}.json"
[ -f "$state" ] || echo '{}' > "$state"

if [ "$event" = "PostToolUse" ]; then
  jq --arg k "$key" 'del(.[$k])' "$state" > "$state.tmp" && mv "$state.tmp" "$state"
  exit 0
fi
[ "$event" = "PostToolUseFailure" ] || exit 0

count=$(jq --arg k "$key" '(.[$k] // 0) + 1' "$state")
jq --arg k "$key" --argjson n "$count" '.[$k] = $n' "$state" > "$state.tmp" && mv "$state.tmp" "$state"
[ "$count" -lt 3 ] && exit 0

msg="同じコマンドが${count}回続けて失敗しました: ${key}
これ以上直さずに止めてください。次の3つを3行で書いて、ユーザーに返し、どう進めるかを決めてもらってください。
1. 何が失敗しているか
2. 次に何を変えれば直ると考えるか（根拠つき）
3. これまでと同じ手を繰り返していないか"
jq -n --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PostToolUseFailure", additionalContext: $m}}'
