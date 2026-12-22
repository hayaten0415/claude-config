#!/bin/bash
# gh pr create を、差分（テストと、lockfile・記録のような自動で作るファイルを除く）が上限を超えるときに止める。
# 目的: ユーザーが1回で読み切れない大きさの PR を、気づかないまま出さないようにする。
# ユーザーと分け方を話して、それでもこの大きさで出すと決めたときは、コマンドの末尾に「# pr-size-ok」を付ける。
LIMIT=400

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'gh pr create' || exit 0
case "$cmd" in *"pr-size-ok"*) exit 0 ;; esac

# 先頭の cd 先、または git -C の先をリポジトリとみなす。無ければセッションの作業ディレクトリ。
dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
[ -z "$dir" ] && exit 0

base=$(printf '%s' "$cmd" | sed -nE 's/.*--base[[:space:]=]+"?([^"[:space:]]+)"?.*/\1/p' | head -1)
# 既定のブランチ（origin/HEAD の先）と比べる。develop 運用でも main 運用でも直さずに使えるようにするため。
[ -z "$base" ] && base=$(git -C "$dir" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
[ -z "$base" ] && base=main
ref="origin/$base"
git -C "$dir" rev-parse --verify -q "$ref" >/dev/null || ref="origin/main"
git -C "$dir" rev-parse --verify -q "$ref" >/dev/null || exit 0

lines=$(git -C "$dir" diff --numstat "$ref"...HEAD -- . \
  ':(exclude)*.test.*' ':(exclude)*.spec.*' ':(exclude)**/__tests__/**' ':(exclude)**/tests/**' \
  ':(exclude)**/test_*.py' ':(exclude)**/*_test.py' ':(exclude)*lock*' ':(exclude)*.snap' ':(exclude)**/eslint-suppressions.json' \
  | awk '$1 != "-" {n += $1 + $2} END {print n + 0}')

[ "$lines" -le "$LIMIT" ] && exit 0

reason="PR の作成を止めました。$ref との差分が、テストを除いて ${lines} 行あり、上限の ${LIMIT} 行を超えています。ユーザーが1回で読み切れる大きさに分けられないか、分け方の案（1 PR = 1つの振る舞い）をユーザーに示して相談してください。ユーザーがこの大きさで出すと決めたときだけ、コマンドの末尾に「# pr-size-ok」を付けて実行し直してください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
