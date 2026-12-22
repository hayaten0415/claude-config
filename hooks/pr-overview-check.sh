#!/bin/bash
# gh pr create / gh pr ready の前に、pr-overview スキルの一覧を自動で出し、直すべき ⚠ があれば止める。
# 目的: 1コミットずつでは気づけない揺れや抜け（API のパス、訳の揺れ、TSDoc の抜け）を、呼び忘れに関係なく PR の前に見る。
# 止めるもの: camelCase/アンダースコア・パスに動詞・長音の混在・TSDoc なし・@param なし
# 止めないもの（人が判断する知らせ）: 新しい根元・文なのに句点なし・@returns なし
# ユーザーが ⚠ を見たうえでこのまま出すと決めたときだけ、コマンドの末尾に「# overview-ok」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'gh pr (create|ready)' || exit 0
case "$cmd" in *"overview-ok"*) exit 0 ;; esac

dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
[ -z "$dir" ] && exit 0
git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || exit 0

base=$(printf '%s' "$cmd" | sed -nE 's/.*--base[[:space:]=]+"?([^"[:space:]]+)"?.*/\1/p' | head -1)
# 既定のブランチ（origin/HEAD の先）と比べる。develop 運用でも main 運用でも直さずに使えるようにするため。
[ -z "$base" ] && base=$(git -C "$dir" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
[ -z "$base" ] && base=main
ref="origin/$base"
git -C "$dir" rev-parse --verify -q "$ref" >/dev/null || exit 0

out=$(python3 "$HOME/.claude/skills/pr-overview/overview.py" "$dir" --base "$ref" 2>/dev/null) || exit 0
blocking=$(printf '%s\n' "$out" | grep '⚠' | grep -E 'camelCase|パスに動詞|混在|TSDoc なし|@param なし')
[ -z "$blocking" ] && exit 0

reason="PR の作成（またはレビューへの提出）を止めました。pr-overview の一覧に、直すべき ⚠ があります。
${blocking}
ユーザーに示し、直すか、このまま出すかを決めてもらってください。ユーザーがこのまま出すと決めたときだけ、コマンドの末尾に「# overview-ok」を付けて実行し直してください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
