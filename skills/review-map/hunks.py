#!/usr/bin/env python3
"""差分の hunk に番号を振り、4つのバケットへの振り分けに漏れと重複が無いかを確かめる。

使い方:
  hunks.py list  <repo> [--base origin/HEAD] [--head HEAD]
  hunks.py check <repo> <振り分けの JSON> [--base ...] [--head ...]

振り分けの JSON は {"判断": ["H1", ...], "消したもの": [...], "テスト": [...], "移しただけ": [...]}。
"""

import argparse
import json
import re
import subprocess
import sys
from dataclasses import dataclass
from typing import Literal

Bucket = Literal["判断", "消したもの", "テスト", "移しただけ"]
BUCKETS: tuple[Bucket, ...] = ("判断", "消したもの", "テスト", "移しただけ")
HUNK_HEADER = re.compile(r"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,(\d+))? @@")


@dataclass(frozen=True)
class Hunk:
    id: str
    path: str
    new_start: int
    added: int
    removed: int


def read_hunks(repo: str, base: str, head: str) -> list[Hunk]:
    # -U0 にするのは、前後の文脈行を数えると「変えた行数」が実際より多く見えるため。
    diff = subprocess.run(
        ["git", "-C", repo, "diff", "-U0", "--no-color", f"{base}...{head}"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    hunks: list[Hunk] = []
    path = ""
    start = added = removed = 0
    in_hunk = False

    def flush() -> None:
        if in_hunk:
            hunks.append(Hunk(f"H{len(hunks) + 1}", path, start, added, removed))

    for line in diff.splitlines():
        if line.startswith("diff --git "):
            flush()
            in_hunk = False
        elif line.startswith("--- a/") and not in_hunk:
            path = line[6:]
        elif line.startswith("+++ b/") and not in_hunk:
            path = line[6:]
        elif m := HUNK_HEADER.match(line):
            flush()
            in_hunk = True
            start, added, removed = int(m.group(2)), 0, 0
        elif in_hunk and line.startswith("+"):
            added += 1
        elif in_hunk and line.startswith("-"):
            removed += 1
    flush()
    return hunks


def cmd_list(hunks: list[Hunk]) -> None:
    for h in hunks:
        print(f"{h.id}\t{h.path}:{h.new_start}\t+{h.added} -{h.removed}")
    print(f"計 {len(hunks)} hunk, +{sum(h.added for h in hunks)} -{sum(h.removed for h in hunks)}")


def cmd_check(hunks: list[Hunk], assignment_path: str) -> int:
    with open(assignment_path, encoding="utf-8") as f:
        raw: dict[str, list[str]] = json.load(f)
    unknown_buckets = set(raw) - set(BUCKETS)
    by_id = {h.id: h for h in hunks}
    seen: dict[str, str] = {}
    problems: list[str] = [f"知らないバケット: {b}" for b in sorted(unknown_buckets)]
    for bucket in BUCKETS:
        for hid in raw.get(bucket, []):
            if hid not in by_id:
                problems.append(f"存在しない hunk: {hid}（{bucket}）")
            elif hid in seen:
                problems.append(f"重複: {hid} が {seen[hid]} と {bucket} の両方にある")
            else:
                seen[hid] = bucket
    problems += [f"漏れ: {h.id} {h.path}:{h.new_start}" for h in hunks if h.id not in seen]

    total = sum(h.added + h.removed for h in hunks)
    for bucket in BUCKETS:
        lines = sum(by_id[i].added + by_id[i].removed for i, b in seen.items() if b == bucket)
        share = lines * 100 // total if total else 0
        print(f"{bucket}\t{lines} 行\t{share}%")
    for p in problems:
        print(f"⚠ {p}")
    if not problems:
        print("✓ すべての hunk がちょうど1つのバケットに入っている")
    return 1 if problems else 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["list", "check"])
    parser.add_argument("repo")
    parser.add_argument("assignment", nargs="?")
    parser.add_argument("--base", default="origin/HEAD")
    parser.add_argument("--head", default="HEAD")
    args = parser.parse_args()

    hunks = read_hunks(args.repo, args.base, args.head)
    if args.command == "list":
        cmd_list(hunks)
        return 0
    if args.assignment is None:
        parser.error("check には振り分けの JSON が要る")
    return cmd_check(hunks, args.assignment)


if __name__ == "__main__":
    sys.exit(main())
