#!/bin/bash
# git commit の前に、ステージした差分で「型を黙らせる・何でも入る型にする」書き方を、理由のコメント無しで足していないかを見て止める。
# 目的: any・Any・型チェックの無視で、取り違えや想定外の値を型で止められなくなるのを防ぐ（~/.claude/CLAUDE.md「型を厳しくする」）。
# 見るもの（足した行だけ）:
#   TypeScript: `: any`・`as any`・`any[]`・`<any>`・`@ts-ignore`・`@ts-expect-error`
#   Python: `: Any`・`-> Any`・`[... Any ...]`・`# type: ignore`・`cast(`
# 通すもの: 同じ行に理由のコメントがある、または直前の行がコメント。
# ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# loose-type-ok」を付ける。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'git commit' || exit 0
case "$cmd" in *"loose-type-ok"*) exit 0 ;; esac

dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
[ -z "$dir" ] && dir="$cwd"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0

found=$(git -C "$top" diff --cached -U0 --diff-filter=ACMR -- '*.ts' '*.tsx' '*.py' | python3 -c '
import re, sys, subprocess
TS = re.compile(r"(:\s*any\b|\bas\s+any\b|\bany\[\]|<any>|@ts-ignore|@ts-expect-error)")
PY = re.compile(r"(:\s*Any\b|->\s*Any\b|\[[^\]]*\bAny\b|#\s*type:\s*ignore|\bcast\()")
top = sys.argv[1]
path = None
lineno = 0
out = []
cache = {}

def staged_lines(p):
    if p not in cache:
        r = subprocess.run(["git", "-C", top, "show", f":{p}"], capture_output=True, text=True)
        cache[p] = r.stdout.splitlines()
    return cache[p]

def has_reason(line, prev, is_py):
    if is_py:
        rest = re.sub(r"#\s*type:\s*ignore(\[[^\]]*\])?", "", line)
        if "#" in rest:
            return True
        return prev.strip().startswith("#")
    rest = re.sub(r"//\s*@ts-(ignore|expect-error)", "", line)
    if "//" in rest or "/*" in rest:
        return True
    p = prev.strip()
    return p.startswith("//") or p.startswith("*") or p.startswith("/*")

for raw in sys.stdin:
    raw = raw.rstrip("\n")
    if raw.startswith("+++ b/"):
        path = raw[6:]
        continue
    m = re.match(r"^@@ -\d+(?:,\d+)? \+(\d+)", raw)
    if m:
        lineno = int(m.group(1))
        continue
    if path is None or not raw.startswith("+") or raw.startswith("+++"):
        continue
    line = raw[1:]
    is_py = path.endswith(".py")
    pat = PY if is_py else TS
    if pat.search(line):
        lines = staged_lines(path)
        prev = lines[lineno - 2] if lineno >= 2 and lineno - 2 < len(lines) else ""
        if not has_reason(line, prev, is_py):
            out.append(f"{path}:{lineno}: {line.strip()}")
    lineno += 1
print("\n".join(out[:20]))
' "$top")

[ -z "$found" ] && exit 0

reason="コミットの前に止めました。足した行に、型を黙らせる・何でも入る型にする書き方が、理由のコメント無しで入っています。
${found}
入りうる値を型に書いて直してください（Literal・列挙・ユニオン型・TypedDict など）。どうしても必要なら、同じ行か直前の行に理由をコメントで書いてください。ユーザーがこのコミットでは省くと決めたときだけ、コマンドの末尾に「# loose-type-ok」を付けてください。"
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
