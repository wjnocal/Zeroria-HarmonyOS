/* Verifies bidirectional scroll-mode chapter transitions and anti-bounce guarantees. */
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const candidates = [process.env.TYPESCRIPT_PATH, 'typescript'];
let ts;
for (const candidate of candidates.filter(Boolean)) {
  try { ts = require(candidate); break; } catch (_) {}
}
if (!ts) throw new Error('Set TYPESCRIPT_PATH to your TypeScript installation.');

function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : `${file}.ets`);
  const mod = { exports: {} };
  const output = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${output}\n})`, { filename: file })(require, mod, mod.exports);
  return mod.exports;
}

const root = path.resolve(__dirname, '..');
const { ScrollChapterLogic } = load(path.join(root, 'entry/src/main/ets/data/ScrollChapterLogic'));
const indexSrc = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/Index.ets'), 'utf8');

let checks = 0;
function test(name, fn) {
  fn();
  checks++;
  console.log(`PASS ${name}`);
}

test('advancing to next chapter requires downward scroll past nextBoundary', () => {
  assert.equal(ScrollChapterLogic.shouldAdvance(1500, 1500, 12, 0, 5), true);
  assert.equal(ScrollChapterLogic.shouldAdvance(1500, 1500, -12, 0, 5), false);
  assert.equal(ScrollChapterLogic.shouldAdvance(1499, 1500, 12, 0, 5), false);
  assert.equal(ScrollChapterLogic.shouldAdvance(1500, 1500, 12, 4, 5), false);
});

test('retreating to previous chapter works via overscroll or top pull only when chapterIndex > 0', () => {
  assert.equal(ScrollChapterLogic.shouldRetreatByOverscroll(-50, 1), true);
  assert.equal(ScrollChapterLogic.shouldRetreatByOverscroll(-50, 0), false);
  assert.equal(ScrollChapterLogic.shouldRetreatByOverscroll(-20, 1), false);
  assert.equal(ScrollChapterLogic.shouldRetreatByPull(0, 60, 2), true);
  assert.equal(ScrollChapterLogic.shouldRetreatByPull(0, 60, 0), false);
  assert.equal(ScrollChapterLogic.shouldRetreatByPull(30, 80, 2), false);
  assert.equal(ScrollChapterLogic.shouldRetreatByPull(0, 30, 2), false);
});

test('retreat landing offset positions near chapter end and never triggers immediate advance bounce', () => {
  for (const boundary of [200, 600, 1800, 4200]) {
    const target = ScrollChapterLogic.retreatTargetOffset(boundary, 800);
    assert.ok(target >= 0 && target < boundary, `target=${target} must be < boundary=${boundary}`);
    assert.equal(ScrollChapterLogic.shouldAdvance(target, boundary, 1, 0, 5), false);
  }
  assert.equal(ScrollChapterLogic.retreatTargetOffset(0, 800), 0);
});

test('Index.ets wires spring overscroll, top pull handler and previous-chapter header', () => {
  assert.match(indexSrc, /\.edgeEffect\(EdgeEffect\.Spring\)/);
  assert.match(indexSrc, /handleScrollTouch/);
  assert.match(indexSrc, /retreatScroll\(\)/);
  assert.match(indexSrc, /下拉或点此返回上一章/);
});

console.log(`${checks} scroll-mode chapter transition checks passed.`);
