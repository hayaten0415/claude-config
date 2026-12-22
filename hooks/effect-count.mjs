// pre-commit-effect.sh から呼ぶ。ステージしたファイルごとに、effect の乱用の warning の数を HEAD と比べ、増えたものを出す。
// 使い方: node effect-count.mjs <リポジトリの根> <プロジェクトの相対パス> <ファイル（リポジトリからの相対パス）>...
// Node API を使うのは、ファイルごとに eslint を2回起動すると遅いため。Node API では一括抑制の記録が効かないが、ここでは記録に関係なく数を比べたいので、その方が都合がよい。
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import path from 'node:path';

const [top, project, ...files] = process.argv.slice(2);
const projectDir = path.join(top, project);
const { ESLint } = createRequire(path.join(projectDir, 'package.json'))('eslint');
const eslint = new ESLint({ cwd: projectDir });

const isTarget = (ruleId) =>
  ruleId?.startsWith('react-you-might-not-need-an-effect/') || ruleId === 'react-hooks/set-state-in-effect';

const show = (ref, file) => {
  try {
    return execFileSync('git', ['-C', top, 'show', `${ref}:${file}`], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
  } catch {
    return null;
  }
};

const count = async (text, file) => {
  const counts = new Map();
  const lines = new Map();
  if (text === null) return { counts, lines };
  const [result] = await eslint.lintText(text, { filePath: path.join(top, file) });
  for (const m of result?.messages ?? []) {
    if (!isTarget(m.ruleId)) continue;
    counts.set(m.ruleId, (counts.get(m.ruleId) ?? 0) + 1);
    lines.set(m.ruleId, [...(lines.get(m.ruleId) ?? []), m.line]);
  }
  return { counts, lines };
};

const out = [];
for (const file of files) {
  const before = await count(show('HEAD', file), file);
  const after = await count(show('', file), file);
  for (const [ruleId, n] of after.counts) {
    const was = before.counts.get(ruleId) ?? 0;
    if (n > was) out.push(`${file}: ${ruleId} ${was}件 → ${n}件（${after.lines.get(ruleId).join('・')}行目）`);
  }
}
if (out.length) console.log(out.join('\n'));
