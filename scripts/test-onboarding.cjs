/* Verifies OnboardingManager v2 state machine: 6 welcome, 13 UI walkthrough, 4 reader, empty-shelf defer, skip & replay. */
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

const mockPrefs = new Map();
const kits = {
  '@kit.AbilityKit': {},
  '@kit.ArkData': {
    preferences: {
      getPreferencesSync: (_ctx, opts) => {
        const name = (opts && opts.name) || 'default';
        if (!mockPrefs.has(name)) mockPrefs.set(name, new Map());
        const map = mockPrefs.get(name);
        return { getSync: (k, d) => (map.has(k) ? map.get(k) : d), putSync: (k, v) => map.set(k, v), flush: () => {} };
      }
    }
  }
};

function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : `${file}.ets`);
  const mod = { exports: {} };
  const output = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const localRequire = (id) => kits[id] ?? require(id);
  vm.runInThisContext(`(function(require,module,exports){${output}\n})`, { filename: file })(localRequire, mod, mod.exports);
  return mod.exports;
}

const root = path.resolve(__dirname, '..');
const { OnboardingManager } = load(path.join(root, 'entry/src/main/ets/data/OnboardingManager'));

let checks = 0;
function test(name, fn) {
  mockPrefs.clear();
  fn();
  checks++;
  console.log(`PASS ${name}`);
}

const ctx = {};

test('step inventory matches 6 welcome + 13 UI walkthrough + 4 reader + 1 empty fallback', () => {
  const welcome = OnboardingManager.STEPS.filter((s) => s.isWelcome);
  const reader = OnboardingManager.STEPS.filter((s) => s.isReader);
  const ui = OnboardingManager.STEPS.filter((s) => !s.isWelcome && !s.isReader && s.id !== 'EMPTY');
  assert.equal(welcome.length, 6);
  assert.equal(ui.length, 13);
  assert.equal(reader.length, 4);
  assert.equal(OnboardingManager.STEPS.length, 24);
});

test('fresh user starts at NAV, can step back in welcome, and persists resume across restarts', () => {
  assert.equal(OnboardingManager.current(ctx).id, 'NAV');
  assert.equal(OnboardingManager.prevStep('NAV'), undefined);
  const t1 = OnboardingManager.nextTransition('NAV', true, false);
  assert.equal(t1.nextStepId, 'BOOKS');
  OnboardingManager.save(ctx, t1.nextStepId, t1.deferred);
  assert.equal(OnboardingManager.current(ctx).id, 'BOOKS');
  assert.equal(OnboardingManager.prevStep('BOOKS').id, 'NAV');
  assert.equal(OnboardingManager.prevStep('DISCOVER'), undefined);
});

test('empty shelf transitions from CACHE to EMPTY and defers reader guide to first text book open', () => {
  const toEmpty = OnboardingManager.nextTransition('CACHE', false, false);
  assert.equal(toEmpty.nextStepId, 'EMPTY');
  assert.equal(toEmpty.deferred, false);
  const defer = OnboardingManager.nextTransition('EMPTY', false, false);
  assert.equal(defer.nextStepId, 'MENU');
  assert.equal(defer.deferred, true);
  OnboardingManager.save(ctx, defer.nextStepId, defer.deferred);
  assert.equal(OnboardingManager.current(ctx), undefined);
  assert.equal(OnboardingManager.deferredReader(ctx).id, 'MENU');

  // Step through deferred reader guide MENU -> CATALOG -> BOOKMARK -> SETTINGS -> done
  let cur = OnboardingManager.deferredReader(ctx).id;
  const visited = [cur];
  while (true) {
    const tr = OnboardingManager.nextTransition(cur, true, true);
    OnboardingManager.save(ctx, tr.nextStepId, tr.deferred);
    if (tr.completed) break;
    cur = tr.nextStepId;
    visited.push(cur);
  }
  assert.deepEqual(visited, ['MENU', 'CATALOG', 'BOOKMARK', 'SETTINGS']);
  assert.equal(OnboardingManager.current(ctx), undefined);
  assert.equal(OnboardingManager.deferredReader(ctx), undefined);
});

test('skip ends immediately and replay restarts at NAV while preserving real visits', () => {
  OnboardingManager.markReaderOpened(ctx);
  OnboardingManager.markOnlineVisited(ctx);
  OnboardingManager.skip(ctx);
  assert.equal(OnboardingManager.current(ctx), undefined);
  const first = OnboardingManager.replay(ctx);
  assert.equal(first.id, 'NAV');
  assert.equal(OnboardingManager.current(ctx).id, 'NAV');
  assert.equal(OnboardingManager.hasOpenedReader(ctx), true);
  assert.equal(OnboardingManager.hasVisitedOnline(ctx), true);
});

console.log(`${checks} Batch 3 onboarding checks passed.`);
