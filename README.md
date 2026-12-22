# claude-config

Claude Code の個人設定（`~/.claude`）のうち、ほかの端末でも使い回したいものを置いている。

| パス | 中身 | 置き場所 |
| --- | --- | --- |
| `CLAUDE.md` | 全プロジェクト共通の指示 | `~/.claude/CLAUDE.md` |
| `hooks/` | コミット・PR 作成などで止める hook | `~/.claude/hooks/` |
| `skills/` | 自作の skill | `~/.claude/skills/` |

## 入れ方

```bash
cp CLAUDE.md ~/.claude/
cp -R hooks ~/.claude/
cp -R skills/* ~/.claude/skills/
```

hooks は、`~/.claude/settings.json` の `hooks` に登録しないと動かない。`settings.json` は端末ごとの permissions を含むので、このリポジトリには置いていない。

## ここに置いていない skill

ほかの人が作った skill は、出どころから入れる。

- explainer-video: <https://github.com/tonkotsuboy/explainer-video-skill>
- gh-stack: <https://github.com/github/gh-stack>
- yomiyasu（MIT、nanaism 作）
- security-audit
