/* Verifies AGPL-3.0-only governance files, rawfile offline copies, and in-app OpenSourcePanel ordering. */
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const root = path.resolve(__dirname, '..');
const rawDir = path.join(root, 'entry/src/main/resources/rawfile/licenses');
let checks = 0;
function test(name, fn) {
  fn();
  checks++;
  console.log(`PASS ${name}`);
}

test('root LICENSE, NOTICE and THIRD_PARTY_NOTICES match offline rawfile copies byte-for-byte', () => {
  for (const name of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) {
    const repoBytes = fs.readFileSync(path.join(root, name));
    const rawBytes = fs.readFileSync(path.join(rawDir, name));
    assert.ok(repoBytes.length > 500, `${name} should be non-empty`);
    assert.ok(repoBytes.equals(rawBytes), `${name} out of sync with rawfile/licenses/${name}`);
  }
  const apache = fs.readFileSync(path.join(rawDir, 'Apache-2.0.txt'), 'utf8');
  assert.match(apache, /Apache License/);
  assert.match(apache, /Version 2\.0/);
});

test('AGPL-3.0-only, brand rules and artwork reference are present', () => {
  const license = fs.readFileSync(path.join(root, 'LICENSE'), 'utf8');
  assert.match(license, /GNU AFFERO GENERAL PUBLIC LICENSE/);
  assert.match(license, /Version 3, 19 November 2007/);
  const notice = fs.readFileSync(path.join(root, 'NOTICE'), 'utf8');
  assert.match(notice, /SPDX-License-Identifier: AGPL-3\.0-only/);
  assert.match(notice, /第 7 条 \(c\)、\(e\)/);
  assert.match(notice, /https:\/\/github\.com\/wjnocal\/Zeroria-HarmonyOS/);
  const artwork = fs.readFileSync(path.join(root, 'docs/Artwork.md'), 'utf8');
  assert.match(artwork, /\[NOTICE\]\(\.\.\/NOTICE\)/);
  const pkg = JSON.parse(fs.readFileSync(path.join(root, 'entry/oh-package.json5'), 'utf8'));
  assert.equal(pkg.license, 'AGPL-3.0-only');
});

test('OpenSourcePanel lists project AGPL and NOTICE before third-party licenses', () => {
  const panel = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/OpenSourcePanel.ets'), 'utf8');
  const agplIdx = panel.indexOf("'LICENSE'");
  const noticeIdx = panel.indexOf("'NOTICE'");
  const thirdIdx = panel.indexOf("'THIRD_PARTY_NOTICES'");
  const apacheIdx = panel.indexOf("'Apache-2.0.txt'");
  assert.ok(agplIdx > 0 && noticeIdx > agplIdx && thirdIdx > noticeIdx && apacheIdx > thirdIdx);
});

console.log(`${checks} Batch 4 license & governance checks passed.`);
