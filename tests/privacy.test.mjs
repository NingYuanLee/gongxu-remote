import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8').replaceAll('\r\n', '\n');
const policy = read('entry/src/main/ets/model/PrivacyPolicy.ets');
const root = read('entry/src/main/ets/pages/Index.ets');

test('offline policy matches the public policy and its content revision', () => {
  const html = read('docs/privacy.html');
  const paragraphs = Array.from(html.matchAll(/<(p|li|h2)(?: [^>]*)?>(.*?)<\/\1>/gs),
    match => match[2].replace(/<[^>]+>/g, '').replaceAll('&amp;', '&'));
  const expected = paragraphs.join('\n\n');
  assert.ok(expected.includes('联系我们') && expected.includes('RustDesk'));
  const embedded = Array.from(policy.matchAll(/"(?:[^"\\]|\\.)*"/g), m => JSON.parse(m[0])).join('');
  assert.equal(embedded, expected);
  assert.ok(policy.includes(createHash('sha256').update(expected).digest('hex').slice(0, 16)));
});

test('startup and refusal paths keep controller initialization behind the consent gate', () => {
  const startup = root.slice(root.indexOf('aboutToAppear()'), root.indexOf('private startRemote()'));
  assert.match(startup, /hasConsent\(POLICY_REVISION\)\)\s*\{\s*this.startRemote\(\)/);
  assert.match(startup, /!this.consentStore.acceptPolicy\(POLICY_REVISION\)\)[^}]*return;\s*\}\s*this.startRemote\(\)/);
  const refusal = startup.slice(startup.indexOf('private declinePrivacy'));
  assert.match(refusal, /terminateSelf/);
  assert.doesNotMatch(refusal, /acceptPolicy|startRemote/);
  assert.doesNotMatch(startup, /controller\.start|refreshPresence|setInterval/);
  assert.equal(root.match(/this\.controller\.start\(/g)?.length, 1);
  assert.equal(root.match(/this\.startRemote\(\)/g)?.length, 2);
});
