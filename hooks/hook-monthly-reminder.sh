#!/bin/bash
# 月に1回、hook の集計を書き出し、見直しの時期を通知する（launchd から呼ぶ）。
out="$HOME/.claude/hook-log/report-$(date +%Y-%m).txt"
mkdir -p "$(dirname "$out")"
"$HOME/.claude/hooks/hook-report.sh" 30 > "$out" 2>&1
osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Claude Code: hook の見直し" sound name "Glass"' -e 'end run' "集計を書き出しました: $out" 2>/dev/null
