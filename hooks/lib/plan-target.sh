# hook から source する。編集するファイルが、計画メモの決まり（plan-required.sh・scope-check.sh）の対象かを判断する。
# 対象外にするもの（コードの編集ではない、または計画は要らないとユーザーが決めたもの）:
#   リポジトリの外、Markdown、docs/ の下、develop・main・master・detached HEAD、計画メモに「plan-skip: <理由>」があるブランチ
# 使い方: plan_target "$file" || exit 0
#   対象なら真を返し、次の変数を決める: top（リポジトリの根）、rel（根からのパス）、branch、repo、memo（計画メモのパス）、plans_dir
plan_target() {
  local file="$1" dir fdir common
  [ -z "$file" ] && return 1

  dir=$(dirname "$file")
  while [ ! -d "$dir" ] && [ "$dir" != "/" ]; do dir=$(dirname "$dir"); done
  top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
  # macOS の /tmp と /private/tmp のように、同じ場所が別の書き方になるのをそろえる。
  top=$(cd "$top" && pwd -P)
  fdir=$(cd "$dir" && pwd -P)
  rel="${fdir#"$top"/}/$(basename "$file")"
  [ "$fdir" = "$top" ] && rel=$(basename "$file")

  case "$file" in *.md|*.mdx) return 1 ;; esac
  case "$rel" in docs/*) return 1 ;; esac

  branch=$(git -C "$top" rev-parse --abbrev-ref HEAD 2>/dev/null)
  case "$branch" in ""|HEAD|develop|main|master) return 1 ;; esac

  common=$(cd "$top" && cd "$(git rev-parse --git-common-dir)" && pwd)
  repo=$(basename "$(dirname "$common")")
  plans_dir="$HOME/.claude/plans/$repo"
  memo="$plans_dir/${branch//\//-}.md"

  [ -f "$memo" ] && grep -Eq '^plan-skip:[[:space:]]*[^[:space:]]' "$memo" && return 1
  return 0
}
