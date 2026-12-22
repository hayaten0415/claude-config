#!/bin/bash
# Claude が編集・作成したファイルに、そのプロジェクトのフォーマッタをかける。
# 目的: フォーマットを記憶や注意に頼らず、編集のたびに機械的に揃える（CI の Check formatter で落ちないように）。
# - JS/TS/JSON/Markdown/CSS/YAML: ファイルから上へたどって最初に見つかった node_modules/.bin/prettier
# - Python: ファイルから上へたどって最初に見つかった .venv/bin/ruff（ruff format）
# 見つからなければ何もしない。フォーマットに失敗しても編集は止めない（構文エラーなどは型チェックやテストで分かる）。
input=$(cat)
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_response.filePath // empty')
[ -z "$file" ] && exit 0
[ -f "$file" ] || exit 0

find_up() {
  # $1: 探す相対パス。ファイルのあるディレクトリから上へたどる。
  local dir
  dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd) || return 1
  while [ "$dir" != "/" ]; do
    if [ -x "$dir/$1" ]; then
      printf '%s' "$dir"
      return 0
    fi
    dir=$(dirname "$dir")
  done
  return 1
}

case "$file" in
  *.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs|*.json|*.md|*.css|*.scss|*.yaml|*.yml)
    root=$(find_up node_modules/.bin/prettier) || exit 0
    # .prettierignore と設定は、prettier のあるプロジェクトのものを使う。
    (cd "$root" && ./node_modules/.bin/prettier --write --ignore-unknown --log-level warn "$file") >/dev/null 2>&1
    ;;
  *.py)
    root=$(find_up .venv/bin/ruff) || exit 0
    (cd "$root" && ./.venv/bin/ruff format --quiet "$file") >/dev/null 2>&1
    ;;
esac
exit 0
