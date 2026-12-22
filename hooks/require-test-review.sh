#!/bin/bash
# git commit を、ルールとメモリを照らし合わせた印が付くまで止める。
# - すべてのコミット: 「# rules-checked」が要る（CLAUDE.md・言語別ガイドライン・メモリの feedback との照合）
# - テストのファイルを含むコミット: 加えて「# tests-reviewed」が要る（テストの観点と tdd スキルとの照合）
# 目的: レビューやユーザーの指摘に頼らず、書いた本人がコミット前に必ず一度止まって確かめるようにする。
# テストかどうかは、コマンドに書かれたパスと、リポジトリでステージ済みのファイルの両方で判定する。
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')

. ~/.claude/hooks/lib/runs.sh
runs "$cmd" 'git commit' || exit 0

need_rules=""
case "$cmd" in *"rules-checked"*) ;; *) need_rules=1 ;; esac

need_tests=""
case "$cmd" in
  *"tests-reviewed"*) ;;
  *)
    pattern='(\.test\.|\.spec\.|__tests__/|(^|[/[:space:]])tests?/|(^|[/[:space:]])test_[^/[:space:]]*\.py|_test\.py)'
    if printf '%s' "$cmd" | grep -Eq "$pattern"; then
      need_tests=1
    else
      # 先頭の cd 先をリポジトリとみなす。無ければセッションの作業ディレクトリ。
      dir=$(printf '%s' "$cmd" | sed -nE 's/^[[:space:]]*cd[[:space:]]+"?([^"[:space:];&]+)"?.*/\1/p' | head -1)
      [ -z "$dir" ] && dir="$cwd"
      if [ -n "$dir" ] && git -C "$dir" diff --cached --name-only 2>/dev/null | grep -Eq "$pattern"; then
        need_tests=1
      fi
    fi
    ;;
esac

[ -z "$need_rules" ] && [ -z "$need_tests" ] && exit 0

reason='コミットの前に止めました。'
if [ -n "$need_rules" ]; then
  reason="${reason} 【ルールとメモリ】このコミットの差分を、次のすべてに1つずつ照らしてください。(1) ~/.claude/CLAUDE.md、リポジトリ直下と変更したディレクトリの CLAUDE.md。(2) 言語別のガイドライン（リポジトリにあれば）。(3) このプロジェクトのメモリの MEMORY.md に載っている feedback の各ファイル。照らした結果（守れているか、外れていればどう直したか）を表でユーザーに示し、コミットのコマンドの末尾に「# rules-checked」を付けて実行し直してください。"
fi
if [ -n "$need_tests" ]; then
  reason="${reason} 【テスト】テストのファイルを含みます。書いた・直したテストを1件ずつ ~/.claude/CLAUDE.md のテスト観点（振る舞いを確かめる、名前で保証が読める、1テスト1関心、実装を変えても壊れない、重複や Red のためだけのテストは消す）と、プロジェクトの .claude/skills/tdd/tests.md の危険信号（呼び出し回数・順序のアサーション、内部のモック）に照らし、結果を表でユーザーに示し、末尾に「# tests-reviewed」も付けてください。"
fi
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
