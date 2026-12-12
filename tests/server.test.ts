import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DEFAULT_ID_PORT,
  DEFAULT_RELAY_PORT,
  checkApiServer,
  checkServerAddress,
  checkServerKey,
  serverIdentity
} from '../entry/src/main/ets/util/ServerAddress';

test('id and relay servers get their own default ports', () => {
  const id = checkServerAddress('203.0.113.5', DEFAULT_ID_PORT, true, 'ID 服务器');
  assert.equal(id.ok, true);
  assert.equal(id.normalized, '203.0.113.5:21116');
  const relay = checkServerAddress('203.0.113.5', DEFAULT_RELAY_PORT, true, '中继服务器');
  assert.equal(relay.normalized, '203.0.113.5:21117');
});

test('explicit port, scheme and trailing slash are normalised', () => {
  const relay = checkServerAddress(' https://relay.example.com:21118/ ', DEFAULT_RELAY_PORT, true, '中继服务器');
  assert.equal(relay.ok, true);
  assert.equal(relay.normalized, 'relay.example.com:21118');
});

test('bad addresses are rejected', () => {
  assert.equal(checkServerAddress('', DEFAULT_ID_PORT, true, 'ID 服务器').ok, false);
  assert.equal(checkServerAddress('', DEFAULT_ID_PORT, false, 'ID 服务器').ok, true);
  assert.equal(checkServerAddress('203.0.113.5:0', DEFAULT_ID_PORT, true, 'ID 服务器').ok, false);
  assert.equal(checkServerAddress('203.0.113.5:70000', DEFAULT_ID_PORT, true, 'ID 服务器').ok, false);
  assert.equal(checkServerAddress('203.0.113.300', DEFAULT_ID_PORT, true, 'ID 服务器').ok, false);
  assert.equal(checkServerAddress('bad host', DEFAULT_ID_PORT, true, 'ID 服务器').ok, false);
  assert.equal(checkServerAddress('[2001:db8::1]:21116', DEFAULT_ID_PORT, true, 'ID 服务器').ok, false);
});

test('api server is optional and gets a scheme', () => {
  assert.equal(checkApiServer('').ok, true);
  assert.equal(checkApiServer('').normalized, '');
  assert.equal(checkApiServer('203.0.113.5:21114').normalized, 'http://203.0.113.5:21114');
  assert.equal(checkApiServer('https://api.example.com').normalized, 'https://api.example.com:21114');
});

test('server key validation', () => {
  assert.equal(checkServerKey('').ok, false);
  assert.equal(checkServerKey('abc def').ok, false);
  assert.equal(checkServerKey('!!!').ok, false);
  const short = checkServerKey('abcd1234');
  assert.equal(short.ok, true);
  assert.ok(short.warning.length > 0);
  const full = checkServerKey('K'.repeat(44));
  assert.equal(full.ok, true);
  assert.equal(full.warning, '');
});

test('server identity changes with the key', () => {
  const a = serverIdentity('203.0.113.5:21116', 'key-a');
  const b = serverIdentity('203.0.113.5:21116', 'key-b');
  const c = serverIdentity('203.0.113.6:21116', 'key-a');
  assert.notEqual(a, b);
  assert.notEqual(a, c);
  assert.equal(a, serverIdentity('203.0.113.5:21116', 'key-a'));
  assert.ok(!a.includes('key-a'));
});
