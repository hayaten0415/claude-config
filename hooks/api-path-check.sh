#!/bin/bash
# 新しい API のパスが kebab-case で REST の形かを確かめて止める。
# 対象: Next.js の pages/api/ と app/api/ の下に、
#   - まだ無いファイルを Write で作るとき（既存のファイルの編集は止めない）
#   - git mv でファイルを移す・名前を変えるとき（Bash を通るので、Write だけでは見逃すため）
# 止める条件: パスに大文字・アンダースコアがある、またはパスの区切りが動詞か「動詞-」で始まる（create-folder など）。
# 動詞の一覧は ~/.claude/hooks/api-verbs.txt にある。
# 目的: 同じ機能の API が別々の根元・書き方に分かれるのを、作る前に防ぐ。
# ユーザーと URL の形を合意したうえで例外にすると決めたときは、ユーザーに作ってもらうか、決まりを見直す。
input=$(cat)
verbs=$(grep -vE '^\s*(#|$)' ~/.claude/hooks/api-verbs.txt | paste -sd'|' -)

check() {
  local rel segments problems=""
  # テストのファイルは API を作らない。__tests__/pages/api/ の下に置く既存の API のテストを止めないよう外す。
  case "$1" in */__tests__/* | *.test.* | *.spec.*) return ;; esac
  rel=$(printf '%s' "$1" | sed -nE 's#(^|.*/)(pages|app)/api/(.*)#\3#p')
  [ -z "$rel" ] && return
  # 拡張子と、Next.js の決まった名前（index・route）を除いてから見る。動的な部分（[folderId]）は名前を自由にしてよい。
  segments=$(printf '%s' "$rel" | sed -E 's#\.(ts|tsx|js|mjs)$##; s#(^|/)(index|route)$##' | tr '/' '\n' | grep -v '^\[.*\]$')
  if printf '%s\n' "$segments" | grep -q '[A-Z_]'; then
    problems="${problems} パスに大文字かアンダースコアがあります（kebab-case にしてください）。"
  fi
  if printf '%s\n' "$segments" | grep -Eq "^(${verbs})(-|$)"; then
    problems="${problems} パスに動詞があります（動作は HTTP メソッドで表してください）。"
  fi
  [ -n "$problems" ] && printf '%s:%s\n' "$rel" "$problems"
}

found=""
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
if [ -n "$cmd" ]; then
  case "$cmd" in *"git mv "*) ;; *) exit 0 ;; esac
  # git mv の行ごとに、最後の引数を移し先として見る。移し先が既存のディレクトリなら、移すファイルの名前を足す。
  while IFS= read -r seg; do
    read -r -a args <<<"$(printf '%s' "$seg" | sed -E "s/^[[:space:]]*git mv//; s/(^| )-[a-zA-Z]+//g; s/[\"']//g")"
    n=${#args[@]}
    [ "$n" -lt 2 ] && continue
    dest=${args[$((n - 1))]}
    for ((i = 0; i < n - 1; i++)); do
      target=$dest
      if [ -d "$dest" ] || [ "$n" -gt 2 ]; then target="${dest%/}/$(basename "${args[$i]}")"; fi
      found="${found}$(check "$target")"$'\n'
    done
  done < <(printf '%s' "$cmd" | tr ';&|' '\n\n\n' | grep -E '^[[:space:]]*git mv ')
else
  path=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty')
  [ -z "$path" ] && exit 0
  [ -e "$path" ] && exit 0
  found=$(check "$path")
fi

found=$(printf '%s' "$found" | grep -v '^$')
[ -z "$found" ] && exit 0

reason="API のパスを止めました。
${found}
~/.claude/CLAUDE.md の「API の設計」に沿って、既存の API と並べた URL の形をユーザーに示し、合意してから作り直してください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
