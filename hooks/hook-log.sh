#!/bin/bash
# hook を包んで動かし、結果を1行ずつ記録する。hook の出力と終了コードは、そのまま返す。
# 目的: どの hook が何回止めたか・抜け道（# xxx-ok など）が何回使われたかを残し、効いていない hook を見つけて削る。
# 使い方（settings.json の command）: ~/.claude/hooks/hook-log.sh ~/.claude/hooks/<hook>.sh
# 記録先: ~/.claude/hook-log/hooks.jsonl（1行1件。見るときは hook-report.sh）
hook="$1"
input=$(cat)
output=$(printf '%s' "$input" | "$hook")
status=$?
printf '%s' "$output"

log_dir="$HOME/.claude/hook-log"
mkdir -p "$log_dir"
result="pass"
if printf '%s' "$output" | jq -e '.hookSpecificOutput.permissionDecision == "deny" or .decision == "block"' >/dev/null 2>&1; then
  result="deny"
elif printf '%s' "$output" | jq -e '.hookSpecificOutput.additionalContext' >/dev/null 2>&1; then
  result="notify"
elif printf '%s' "$output" | jq -e '.systemMessage' >/dev/null 2>&1; then
  result="warn"
fi
[ "$status" -ne 0 ] && result="error"

# 抜け道は、コマンドの末尾の「# xxx-ok」「# xxx-skip」を拾う。
escape=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' | grep -oE '# [a-z-]+-(ok|skip)\b' | sed 's/^# //' | paste -sd, -)

printf '%s' "$input" | jq -c \
  --arg hook "$(basename "$hook" .sh)" --arg result "$result" --arg escape "$escape" --argjson status "$status" \
  '{ts: (now | todate), hook: $hook, event: .hook_event_name, tool: .tool_name, result: $result, escape: $escape, status: $status,
    target: ((.tool_input.command // .tool_input.file_path // "") | tostring | .[0:120]), session: .session_id}' \
  >> "$log_dir/hooks.jsonl" 2>/dev/null
exit "$status"
