#!/bin/bash
# git commit のメッセージに、設計の意図（なぜこうしたか・採らなかった案）が書かれているかを見て止める。
# 目的: あとからコミットを読んだ人（自分も含む）が、差分だけでは分からない判断の理由を追えるようにする。
# 見るもの: メッセージの本文に、行頭が「なぜ:」と「採らなかった案:」の段落があり、どちらも中身があること。
#   採らなかった案が本当に無いときは「採らなかった案: なし（〜だから）」と理由を書く。
# 見ないもの: --no-edit、メッセージを指定しないコミット（エディタで書く・merge の続きなど）。
# ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# intent-skip」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'git commit' || exit 0
case "$cmd" in *"intent-skip"*|*"--no-edit"*) exit 0 ;; esac
printf '%s' "$cmd" | grep -qE -- '(^|[[:space:]])(-[a-zA-Z]*m|-F|--file|--message)([[:space:]=]|$)' || exit 0

# -F <ファイル> ならそのファイルを、それ以外（-m やヒアドキュメント）はコマンドの文字列をメッセージとして見る。
msg="$cmd"
file=$(printf '%s' "$cmd" | sed -nE 's/.*(-F|--file)[[:space:]=]+"?([^"[:space:]]+)"?.*/\2/p' | head -1)
if [ -n "$file" ] && [ "$file" != "-" ] && [ -f "$file" ]; then
  msg=$(cat "$file")
fi

missing=$(printf '%s' "$msg" | python3 -c '
import re, sys
text = sys.stdin.read()
out = []
for label in ("なぜ", "採らなかった案"):
    m = re.search(rf"^{label}[:：][ \t]*(.*)$", text, re.M)
    if not m:
        out.append(f"「{label}:」の段落がありません")
        continue
    following = text[m.end():].split("\n\n")[0].strip()
    if not m.group(1).strip() and not following:
        out.append(f"「{label}:」の中身が空です")
print("\n".join(out))
')
[ -z "$missing" ] && exit 0

reason="コミットを止めました。メッセージに設計の意図が書かれていません。
${missing}
本文に次の2つを書いてください（長くてよい）。
なぜ: この形にした理由（何を守りたいか、どんな判断をしたか）
採らなかった案: 考えたほかの案と、採らなかった理由（本当に無いときは「なし（〜だから）」）
ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# intent-skip」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
