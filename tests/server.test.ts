import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DEFAULT_ID_PORT,
  DEFAULT_RELAY_PORT,
  checkApiServer,
  checkServerAddress,
  checkServerKey,
  endpointIdentity,
  firstServerMismatch,
  keyIdentity,
  serverIdentity,
  serverMatchesSaved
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

test('endpoint identity ignores scheme, case and the default port', () => {
  assert.equal(endpointIdentity('https://ID.Example.com', DEFAULT_ID_PORT), 'id.example.com:21116');
  assert.equal(endpointIdentity(' id.example.com:21116 ', DEFAULT_ID_PORT), 'id.example.com:21116');
  assert.equal(endpointIdentity('203.0.113.5:21118', DEFAULT_RELAY_PORT), '203.0.113.5:21118');
  assert.equal(endpointIdentity('', DEFAULT_ID_PORT), '');
  assert.equal(endpointIdentity('bad host', DEFAULT_ID_PORT), '');
});

test('key identity ignores whitespace, base64 variant and padding', () => {
  assert.equal(keyIdentity(' ab-cd_ef== '), 'ab+cd/ef');
  assert.equal(keyIdentity('ab+cd/ef'), 'ab+cd/ef');
  assert.equal(keyIdentity(''), '');
});

test('the kernel read-back must equal the saved server, and fails closed', () => {
  const saved = { idServer: '203.0.113.5:21116', relayServer: '203.0.113.5:21117', key: 'K'.repeat(44) };
  assert.equal(serverMatchesSaved({ ...saved }, saved), true);
  assert.equal(serverMatchesSaved(
    { idServer: '203.0.113.5', relayServer: 'HTTPS://203.0.113.5:21117', key: 'K'.repeat(44) }, saved), true);
  assert.equal(serverMatchesSaved(
    { idServer: '203.0.113.5:21118', relayServer: '203.0.113.5:21117', key: 'K'.repeat(44) }, saved), false);
  assert.equal(serverMatchesSaved(
    { idServer: '198.51.100.9:21116', relayServer: '203.0.113.5:21117', key: 'K'.repeat(44) }, saved), false);
  assert.equal(serverMatchesSaved(
    { idServer: '203.0.113.5:21116', relayServer: '', key: 'K'.repeat(44) }, saved), false);
  assert.equal(serverMatchesSaved(
    { idServer: '203.0.113.5:21116', relayServer: '203.0.113.5:21117', key: '' }, saved), false);
  assert.equal(serverMatchesSaved(
    { idServer: '203.0.113.5:21116', relayServer: '203.0.113.5:21117', key: 'A'.repeat(44) }, saved), false);
  assert.equal(serverMatchesSaved({ idServer: '', relayServer: '', key: '' }, saved), false);
});

test('the mismatch report names the first field that differs', () => {
  const saved = { idServer: '203.0.113.5:21116', relayServer: '203.0.113.5:21117', key: 'K'.repeat(44) };
  assert.equal(firstServerMismatch({ ...saved }, saved), '');
  assert.equal(firstServerMismatch({ ...saved, idServer: '198.51.100.9:21116' }, saved), 'idServer');
  assert.equal(firstServerMismatch({ ...saved, idServer: '' }, saved), 'idServer');
  assert.equal(firstServerMismatch({ ...saved, relayServer: '203.0.113.5:21118' }, saved), 'relayServer');
  assert.equal(firstServerMismatch({ ...saved, key: 'A'.repeat(44) }, saved), 'key');
  assert.equal(firstServerMismatch({ ...saved, key: '' }, saved), 'key');
});
