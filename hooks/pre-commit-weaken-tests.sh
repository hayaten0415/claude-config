#!/bin/bash
# git commit の前に、ステージした差分で、テストや lint を弱めて通す変更が、理由無しで入っていないかを見て止める。
# 目的: 実装に合わせてテストを消す・飛ばす・確かめを減らすと、テストが通っても要求を満たした証拠にならない（Agentic Engineering 12・13章）。
# 見るもの:
#   - テストのファイルを消した
#   - .skip・.only・xit・xdescribe・it.todo・pytest の skip・unittest の skip を足した
#   - テストのファイルで、expect・assert の数が減った
#   - eslint-disable を、理由（`-- 理由`）無しで足した
# 通すもの: コミットメッセージに「テストを弱める理由:」の行があり、中身がある（eslint-disable は `-- 理由` を書けば通る）。
# ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# weaken-ok」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'git commit' || exit 0
case "$cmd" in *"weaken-ok"*) exit 0 ;; esac

dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0

# コミットメッセージ（-F ファイルならその中身、それ以外はコマンドの文字列）に理由があれば通す。
msg="$cmd"
file=$(printf '%s' "$cmd" | sed -nE 's/.*(-F|--file)[[:space:]=]+"?([^"[:space:]]+)"?.*/\2/p' | head -1)
[ -n "$file" ] && [ "$file" != "-" ] && [ -f "$file" ] && msg=$(cat "$file")
printf '%s' "$msg" | grep -qE '^テストを弱める理由[:：][[:space:]]*[^[:space:]]' && exit 0

found=$(git -C "$top" diff --cached -U0 --diff-filter=ACMRD -- '*.ts' '*.tsx' '*.js' '*.jsx' '*.mjs' '*.py' | python3 -c '
import re, sys
TEST = re.compile(r"(\.test\.|\.spec\.|__tests__/|(^|/)tests?/|(^|/)test_[^/]*\.py$|_test\.py$)")
SKIP = re.compile(r"(\b(it|test|describe)\.(skip|only|todo)\b|\b(xit|xdescribe|fit|fdescribe)\(|@pytest\.mark\.skip|\bpytest\.skip\(|@unittest\.skip)")
CHECK = re.compile(r"(\bexpect\(|\bassert\b|\bassert[A-Z]\w*\(|\.assert_\w+\()")
DISABLE = re.compile(r"eslint-disable")
out = []
path = None
deleted = False
counts = {}
for raw in sys.stdin:
    raw = raw.rstrip("\n")
    if raw.startswith("diff --git "):
        path = None
        deleted = False
        continue
    if raw.startswith("deleted file mode"):
        deleted = True
        continue
    if raw.startswith("--- a/"):
        if deleted:
            p = raw[6:]
            if TEST.search(p):
                out.append(f"{p}: テストのファイルを消した")
        continue
    if raw.startswith("+++ "):
        path = raw[6:] if raw.startswith("+++ b/") else None
        continue
    if path is None or raw.startswith("@@"):
        continue
    sign, line = raw[:1], raw[1:]
    if sign not in "+-":
        continue
    is_test = bool(TEST.search(path))
    if sign == "+" and SKIP.search(line):
        out.append(f"{path}: テストを飛ばす・絞る書き方を足した: {line.strip()[:80]}")
    if sign == "+" and DISABLE.search(line) and " -- " not in line:
        out.append(f"{path}: eslint-disable を理由（-- 理由）無しで足した: {line.strip()[:80]}")
    if is_test and CHECK.search(line):
        counts[path] = counts.get(path, 0) + (1 if sign == "+" else -1)
for p, n in counts.items():
    if n < 0:
        out.append(f"{p}: expect・assert が {-n} 個減った")
print("\n".join(out[:20]))
')
[ -z "$found" ] && exit 0

reason="コミットを止めました。テストや lint を弱めて通す変更が、理由無しで入っています。
${found}
実装に合わせてテストを弱めていないかを見直してください。要求が変わってテストを直すなど、本当に必要なら、コミットメッセージに「テストを弱める理由: 〜」の行を書いてください（eslint-disable は、その行に「-- 理由」を書けば通ります）。ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# weaken-ok」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
