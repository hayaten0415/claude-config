# hook から source する。コマンドが、指定したコマンド（git commit、gh pr create など）を本当に実行するかを判断する。
# 文字列に含まれるだけ（echo・grep・ヒアドキュメントの中身など）では反応しないよう、
# 1行目を ; && || | で区切り、どこかの区切りの先頭がそのコマンドであるときだけ真にする。
# 使い方: runs "$cmd" 'git commit' || exit 0
#         runs "$cmd" 'gh pr (create|ready)' || exit 0
runs() {
  local cmd="$1" sub="$2" head rest
  head=${sub%% *}
  rest=${sub#* }
  printf '%s\n' "$cmd" | head -1 | tr ';&|' '\n\n\n' \
    | grep -qE "^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*${head}([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+${rest}([[:space:]]|$)"
}
