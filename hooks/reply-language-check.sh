#!/bin/bash
# 返事を終える前に、最後の返事が日本語かを見る。英語が多ければ止めて、日本語で書き直させる。
# 目的: ユーザーへの返事を英語で書く失敗が、言語の設定と CLAUDE.md があっても繰り返し起きた（2026-12-16 に何度も）。
# 判定: コード・URL・パスを除いた本文で、かな・漢字の文字数と英字の文字数を比べる（lib/reply-language-count.py）。
# 本文は入力の last_assistant_message から読む。transcript は hook の時点でまだ最後の返事が書かれていないことがある。
input=$(cat)
session=$(printf '%s' "$input" | jq -r '.session_id // "unknown"')
count_file="$HOME/.claude/hook-log/reply-language-blocks-$session"

counts=$(printf '%s' "$input" | jq -r '.last_assistant_message // empty' | python3 -I ~/.claude/hooks/lib/reply-language-count.py)
if [ -n "$counts" ]; then
  read -r japanese latin <<< "$counts"
  # 短い返事や、識別子として混ざる英字では止めない。英字が かな・漢字の2倍を超えたら英語の返事とみなす。
  if [ "$latin" -ge 80 ] && [ "$latin" -gt $((japanese * 2)) ]; then
    # 書き直しがまた英語でも止める。ただし続けて3回止めたら、止め続けないように通す。
    blocks=$(cat "$count_file" 2>/dev/null || echo 0)
    if [ "$blocks" -lt 3 ]; then
      echo $((blocks + 1)) > "$count_file"
      reason="最後の返事が英語で書かれています（かな・漢字 ${japanese} 字、英字 ${latin} 字）。ユーザーへの返事は必ず日本語で書きます。同じ内容を日本語で書き直して、もう一度返してください。"
      jq -n --arg r "$reason" '{decision: "block", reason: $r}'
      exit 0
    fi
  fi
fi
rm -f "$count_file"
exit 0
