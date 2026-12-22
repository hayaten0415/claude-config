#!/usr/bin/env python3
"""PR を出す前に、差分の全体を3つの一覧に並べる。

1. 足した・移した API の URL（kebab-case か、動詞が無いか、新しい根元か）
2. 足した・変えた画面の文言（ja の訳。長音の揺れ、句点の有無）
3. 新しく export したものと TSDoc（概要・@param・@returns）の有無

使い方: overview.py [リポジトリのパス] [--base origin/HEAD] [--head HEAD]
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path, PurePosixPath

# API のパスに入れない動詞。hook と同じ一覧を読む（判断を1か所に置くため）。
VERBS = {
    line.strip()
    for line in (Path.home() / ".claude/hooks/api-verbs.txt").read_text().splitlines()
    if line.strip() and not line.startswith("#")
}
TEST_PATTERN = re.compile(r"(\.test\.|\.spec\.|__tests__/|(^|/)tests?/)")


def git(repo: str, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", repo, *args], capture_output=True, text=True, check=True
    ).stdout


def show(repo: str, ref: str, path: str) -> str | None:
    try:
        return git(repo, "show", f"{ref}:{path}")
    except subprocess.CalledProcessError:
        return None


def api_url(path: str) -> str | None:
    m = re.search(r"(?:^|/)(?:pages|app)/api/(.+)$", path)
    if not m:
        return None
    rel = re.sub(r"\.(ts|tsx|js|mjs)$", "", m.group(1))
    rel = re.sub(r"(^|/)(index|route)$", "", rel)
    return "/api/" + re.sub(r"\[([^\]]+)\]", r"{\1}", rel)


def api_section(repo: str, base: str, head: str) -> list[str]:
    out = []
    status = git(repo, "diff", "--name-status", "-M", f"{base}...{head}")
    for line in status.splitlines():
        parts = line.split("\t")
        kind, path = parts[0], parts[-1]
        if not (kind.startswith("A") or kind.startswith("R")):
            continue
        if TEST_PATTERN.search(path):
            continue
        url = api_url(path)
        if url is None:
            continue
        segments = [s for s in url.split("/")[2:] if s and not s.startswith("{")]
        marks = []
        if any(re.search(r"[A-Z_]", s) for s in segments):
            marks.append("camelCase/アンダースコア")
        if any(s.split("-")[0] in VERBS for s in segments):
            marks.append("パスに動詞")
        root = url.split("/")[2] if len(url.split("/")) > 2 else ""
        root_dir = re.sub(r"(pages|app)/api/.*$", r"\1/api/", path) + root
        if root and not git(repo, "ls-tree", "-d", base, root_dir).strip():
            marks.append(f"新しい根元 /api/{root}")
        label = "移動" if kind.startswith("R") else "追加"
        out.append(f"- [{label}] {url}" + (f"  ⚠ {'、'.join(marks)}" if marks else ""))
    return out


def strings_section(repo: str, base: str, head: str) -> list[str]:
    out = []
    files = git(repo, "diff", "--name-only", f"{base}...{head}").splitlines()
    ja_files = [f for f in files if re.search(r"locales/ja/[^/]+\.json$", f)]
    for path in ja_files:
        before = json.loads(show(repo, base, path) or "{}")
        after = json.loads(show(repo, head, path) or "{}")
        changed = {k: v for k, v in after.items() if before.get(k) != v}
        if not changed:
            continue
        all_text = "".join(str(v) for v in after.values())
        out.append(f"{path}")
        for key, value in changed.items():
            marks = []
            for word in re.findall(r"[ァ-ヴ]+ー", str(value)):
                if word[:-1] in all_text.replace(word, ""):
                    marks.append(f"「{word}」と「{word[:-1]}」が混在")
            # ボタンや見出しの短い文言には句点を付けないので、文として終わるものだけを見る。
            if re.search(r"(ます|ました|ません|でした|ください|です)$", str(value)):
                marks.append("文なのに句点なし")
            out.append(
                f"  - {value}" + (f"  ⚠ {'、'.join(marks)}" if marks else "")
            )
    return out


EXPORT = re.compile(
    r"^export\s+(?:default\s+)?(?:async\s+)?(const|let|function|type|interface|class|enum)\s+(\w+)"
)


def doc_before(lines: list[str], index: int) -> str:
    j = index - 1
    if j < 0 or not lines[j].strip().endswith("*/"):
        return ""
    block = []
    while j >= 0:
        block.insert(0, lines[j])
        if lines[j].strip().startswith("/**"):
            return "\n".join(block)
        j -= 1
    return ""


def is_function(kind: str, lines: list[str], index: int) -> tuple[bool, bool]:
    """関数かどうかと、引数を取るかどうかを返す。"""
    head = " ".join(lines[index : index + 3])
    if kind == "function":
        return True, not re.search(r"\(\s*\)", head)
    if kind == "const" and re.search(r"=\s*(async\s*)?(\(|\w+\s*=>)", head):
        return True, not re.search(r"=\s*(async\s*)?\(\s*\)", head)
    return False, False


def exports_section(repo: str, base: str, head: str) -> list[str]:
    out = []
    diff = git(repo, "diff", "-U0", f"{base}...{head}", "--", "*.ts", "*.tsx")
    current = None
    added: dict[str, set[str]] = {}
    for line in diff.splitlines():
        if line.startswith("+++ b/"):
            current = line[6:]
            continue
        if current and line.startswith("+") and not TEST_PATTERN.search(current):
            m = EXPORT.match(line[1:])
            if m:
                added.setdefault(current, set()).add(m.group(2))
    for path, names in added.items():
        text = show(repo, head, path)
        if text is None:
            continue
        lines = text.splitlines()
        for i, line in enumerate(lines):
            m = EXPORT.match(line)
            if not m or m.group(2) not in names:
                continue
            kind, name = m.group(1), m.group(2)
            doc = doc_before(lines, i)
            marks = []
            if not doc:
                marks.append("TSDoc なし")
            else:
                func, takes_args = is_function(kind, lines, i)
                if func and takes_args and "@param" not in doc:
                    marks.append("@param なし")
                if func and "@returns" not in doc:
                    marks.append("@returns なし（何も返さないなら不要）")
            out.append(
                f"- {path}:{i + 1} {name}"
                + (f"  ⚠ {'、'.join(marks)}" if marks else "  ✓")
            )
    return out


STR_TS = re.compile(r"\b(\w+)\??\s*:\s*string\b(?!\s*\|)")
STR_PY = re.compile(r"\b(\w+)\s*:\s*str\b(?!\s*\|)")


def broad_string_section(repo: str, base: str, head: str) -> list[str]:
    """新しく足した引数・フィールドのうち、型が str・string だけのものを並べる。

    本当に何でも入る文字列（名前・本文など）もあるので、止めずに人が見る一覧にする。
    """
    out = []
    diff = git(repo, "diff", "-U0", f"{base}...{head}", "--", "*.ts", "*.tsx", "*.py")
    path = None
    lineno = 0
    for raw in diff.splitlines():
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
        if not TEST_PATTERN.search(path) and not line.lstrip().startswith(("//", "#", "*")):
            pat = STR_PY if path.endswith(".py") else STR_TS
            names = [n for n in pat.findall(line)]
            if names:
                out.append(f"- {path}:{lineno} {', '.join(names)}  ⚠ str/string")
        lineno += 1
    return out


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("repo", nargs="?", default=".")
    parser.add_argument("--base", default="origin/HEAD")
    parser.add_argument("--head", default="HEAD")
    args = parser.parse_args()
    repo = git(args.repo, "rev-parse", "--show-toplevel").strip()

    sections = [
        ("1. 足した・移した API の URL", api_section),
        ("2. 足した・変えた画面の文言（ja）", strings_section),
        ("3. 新しく export したものと TSDoc", exports_section),
        ("4. 新しく足した str・string の引数・フィールド", broad_string_section),
    ]
    print(f"{args.base}...{args.head} の差分\n")
    for title, build in sections:
        lines = build(repo, args.base, args.head)
        print(f"## {title}")
        print("\n".join(lines) if lines else "（なし）")
        print()


if __name__ == "__main__":
    sys.exit(main())
