import test from 'node:test';
import assert from 'node:assert/strict';
import { groupDigits, parseTarget } from '../entry/src/main/ets/util/TargetParser';

test('numeric id with grouping spaces stays a string', () => {
  const parsed = parseTarget(' 123 456 789 ');
  assert.equal(parsed.kind, 'id');
  assert.equal(parsed.value, '123456789');
  assert.equal(parsed.display, '123 456 789');
});

test('id length limits', () => {
  assert.equal(parseTarget('12345').kind, 'invalid');
  assert.equal(parseTarget('123456').kind, 'id');
  assert.equal(parseTarget('123456789012').kind, 'id');
  assert.equal(parseTarget('1234567890123').kind, 'invalid');
});

test('ipv4 direct target with and without port', () => {
  const bare = parseTarget('192.0.2.10');
  assert.equal(bare.kind, 'ip');
  assert.equal(bare.value, '192.0.2.10');
  assert.equal(bare.port, 0);
  const withPort = parseTarget('192.0.2.10:21116');
  assert.equal(withPort.kind, 'ip');
  assert.equal(withPort.value, '192.0.2.10:21116');
  assert.equal(withPort.port, 21116);
});

test('invalid targets are rejected with a reason', () => {
  assert.equal(parseTarget('').kind, 'invalid');
  assert.equal(parseTarget('192.0.2.256').kind, 'invalid');
  assert.equal(parseTarget('192.0.2.10:0').kind, 'invalid');
  assert.equal(parseTarget('192.0.2.10:70000').kind, 'invalid');
  assert.equal(parseTarget('192.0.2.10:abc').kind, 'invalid');
  assert.equal(parseTarget('office.example.com').kind, 'invalid');
  assert.equal(parseTarget('[2001:db8::1]:21116').kind, 'invalid');
  assert.equal(parseTarget('192.0.2.10:21116:1').kind, 'invalid');
  assert.ok(parseTarget('192.0.2.10:0').error.length > 0);
});

test('groupDigits', () => {
  assert.equal(groupDigits('123456789'), '123 456 789');
  assert.equal(groupDigits('1234567'), '1 234 567');
  assert.equal(groupDigits('123'), '123');
});
