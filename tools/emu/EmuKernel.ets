/**
 * Stand-in kernel for the emulator build (tools/build_emu_hap.ps1).
 *
 * Pure ArkTS, no native code. It answers the same calls with the same JSON shapes as the
 * native HAR, so the pages, the session state machine and the touch engine can be exercised
 * on an x86_64 emulator where the arm64-only HAR cannot load. It never opens a socket and
 * never draws a frame: the picture area stays black.
 *
 * The scenario comes from the first digit of the target ID; an IP target always succeeds:
 *   1 success                      6 unexpected close 5 s after connecting
 *   2 password prompt              7 the kernel never answers (app-side timeouts)
 *   3 wrong password once          8 event channel breaks 5 s after connecting
 *   4 password, then 2FA           9 sessionStart fails
 *   5 the peer refuses             0 keyboard permission revoked 3 s after connecting
 *
 * Server settings: a public key of 'bad' makes the kernel refuse the config with per-field
 * errors, 'drift' makes the read-back relay server differ, 'driftkey' the key, and 'public'
 * makes the read-back claim a public server. Any other value is stored and read back as is.
 *
 * Nothing typed or configured is logged: only event types, coordinates, key names and text
 * lengths.
 */
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0001;
const TAG = 'LingqiEmu';

interface EmuServerFields {
  mode?: string;
  idServer?: string;
  relayServer?: string;
  apiServer?: string;
  key?: string;
}

interface EmuServerReadback {
  mode?: string;
  idServer?: string;
  relayServer?: string;
  apiServer?: string;
  key?: string;
  usingPublicServer?: boolean;
}

interface EmuServerErrors {
  idServer?: string;
  relayServer?: string;
  apiServer?: string;
}

interface EmuServerResponse {
  ok: boolean;
  action: string;
  message?: string;
  errors?: EmuServerErrors;
  config?: EmuServerReadback;
  usingPublicServer?: boolean;
}

interface EmuInitResponse {
  ok: boolean;
  message?: string;
}

interface EmuSessionSnapshot {
  sessionId: string;
  coreSessionId?: string;
  phase: string;
  lastError?: string;
}

interface EmuEvent {
  name: string;
  type?: string;
  title?: string;
  text?: string;
  secure?: string;
  direct?: string;
  stream_type?: string;
  hostname?: string;
  platform?: string;
  version?: string;
  displays?: string;
  current_display?: string;
  keyboard?: string;
  fingerprint?: string;
  show?: string;
  message?: string;
}

interface EmuActionResponse {
  ok: boolean;
  action: string;
  message?: string;
  session?: EmuSessionSnapshot;
  events?: EmuEvent[];
}

interface EmuDisplay {
  x: number;
  y: number;
  width: number;
  height: number;
}

interface EmuStartOptions {
  isViewOnly?: boolean;
  forceRelay?: boolean;
}

interface EmuLoginPayload {
  password?: string;
  remember?: boolean;
}

interface EmuKeyPayload {
  name?: string;
  down?: boolean;
  press?: boolean;
}

interface EmuMousePayload {
  type?: string;
  buttons?: string;
  x?: string;
  y?: string;
}

class PendingEvent {
  dueAt: number;
  event: EmuEvent;

  constructor(dueAt: number, event: EmuEvent) {
    this.dueAt = dueAt;
    this.event = event;
  }
}

class EmuSession {
  id: string = '';
  scenario: string = '1';
  viewOnly: boolean = false;
  phase: string = 'created';
  pending: PendingEvent[] = [];
  passwordAttempts: number = 0;
  brokenAt: number = 0;
}

let storedConfig: EmuServerReadback = {
  mode: 'custom',
  idServer: '',
  relayServer: '',
  apiServer: '',
  key: '',
  usingPublicServer: false
};
let configMode: string = 'plain';
const sessions: Map<string, EmuSession> = new Map<string, EmuSession>();

let downCount: number = 0;
let upCount: number = 0;
let moveCount: number = 0;
let wheelCount: number = 0;
let keyCount: number = 0;
let textCount: number = 0;
let lastMoveLogAt: number = 0;

function reply(ok: boolean, action: string, message: string): string {
  const response: EmuActionResponse = { ok: ok, action: action, message: message };
  return JSON.stringify(response);
}

function snapshot(session: EmuSession): EmuSessionSnapshot {
  const value: EmuSessionSnapshot = { sessionId: session.id, phase: session.phase };
  return value;
}

function push(session: EmuSession, delayMs: number, event: EmuEvent): void {
  session.pending.push(new PendingEvent(Date.now() + delayMs, event));
}

function displaysJson(): string {
  const displays: EmuDisplay[] = [
    { x: 0, y: 0, width: 1920, height: 1080 },
    { x: 1920, y: 0, width: 1280, height: 1024 }
  ];
  return JSON.stringify(displays);
}

/** The path every successful scenario takes: channel ready, peer info, keyboard permission. */
function enqueueConnected(session: EmuSession, delayMs: number): void {
  const ready: EmuEvent = { name: 'connection_ready', secure: 'true', direct: 'false', stream_type: 'relay' };
  push(session, delayMs, ready);
  const peer: EmuEvent = {
    name: 'peer_info',
    hostname: 'EMU-WINDOWS',
    platform: 'Windows 11',
    version: '1.5.5',
    displays: displaysJson(),
    current_display: '0'
  };
  push(session, delayMs + 200, peer);
  const permission: EmuEvent = { name: 'permission', keyboard: 'true' };
  push(session, delayMs + 400, permission);
  session.phase = 'connecting';
}

function scenarioOf(target: string): string {
  const digits = target.replace(/\s+/g, '');
  if (/^[0-9]{6,12}$/.test(digits)) {
    return digits.charAt(0);
  }
  return '1';
}

function enqueueStart(session: EmuSession): void {
  const scenario = session.scenario;
  if (scenario === '2' || scenario === '3' || scenario === '4') {
    const prompt: EmuEvent = {
      name: 'msgbox',
      type: 'input-password',
      title: 'Password',
      text: '模拟：请输入被控端密码'
    };
    push(session, 400, prompt);
    return;
  }
  if (scenario === '5') {
    const refused: EmuEvent = {
      name: 'msgbox',
      type: 'error',
      title: 'Connection Error',
      text: '模拟：被控端拒绝了连接'
    };
    push(session, 400, refused);
    const close: EmuEvent = { name: 'close' };
    push(session, 500, close);
    return;
  }
  if (scenario === '7') {
    session.phase = 'connecting';
    return;
  }
  if (scenario === '9') {
    return;
  }
  enqueueConnected(session, 400);
  if (scenario === '0') {
    const readOnly: EmuEvent = { name: 'permission', keyboard: 'false' };
    push(session, 3600, readOnly);
  } else if (scenario === '6') {
    const close: EmuEvent = { name: 'close' };
    push(session, 5600, close);
  } else if (scenario === '8') {
    session.brokenAt = Date.now() + 5600;
  }
}

// ---- runtime ---------------------------------------------------------------------------

export function buildMarker(): string {
  return 'emu-standalone';
}

export function nativeVersion(): string {
  return '0.0.0-emu';
}

export function runtimeInit(appDir: string, deviceName: string): string {
  hilog.info(DOMAIN, TAG, 'emu init device=%{public}s dirLength=%{public}d', deviceName, appDir.length);
  const response: EmuInitResponse = { ok: true, message: '' };
  return JSON.stringify(response);
}

export function runtimeSetServerConfig(configJson: string): string {
  let fields: EmuServerFields = { mode: 'custom', idServer: '', relayServer: '', apiServer: '', key: '' };
  try {
    fields = JSON.parse(configJson) as EmuServerFields;
  } catch (error) {
    const broken: EmuServerResponse = {
      ok: false,
      action: 'set_server_config',
      message: '模拟：配置不是合法 JSON'
    };
    return JSON.stringify(broken);
  }
  const key = (fields.key ?? '').trim();
  if (key === 'bad') {
    const errors: EmuServerErrors = {
      idServer: '模拟：ID 服务器不可达',
      relayServer: '模拟：中继服务器端口未开放'
    };
    const refused: EmuServerResponse = {
      ok: false,
      action: 'set_server_config',
      message: '模拟：内核拒绝了该配置',
      errors: errors
    };
    return JSON.stringify(refused);
  }
  storedConfig = {
    mode: 'custom',
    idServer: fields.idServer ?? '',
    relayServer: fields.relayServer ?? '',
    apiServer: fields.apiServer ?? '',
    key: key,
    usingPublicServer: false
  };
  if (key === 'drift') {
    configMode = 'driftRelay';
  } else if (key === 'driftkey') {
    configMode = 'driftKey';
  } else if (key === 'public') {
    configMode = 'public';
  } else {
    configMode = 'plain';
  }
  hilog.info(DOMAIN, TAG, 'emu server config mode=%{public}s', configMode);
  const applied: EmuServerResponse = {
    ok: true,
    action: 'set_server_config',
    message: '',
    config: storedConfig
  };
  return JSON.stringify(applied);
}

export function runtimeGetDefaultPrivacyModeImpl(): string {
  return 'emu-privacy';
}

export function runtimeGetPeerActionState(peerId: string): string {
  return '{"hasStoredPassword":true}';
}

export function runtimeForgetPeerPassword(peerId: string): string {
  hilog.info(DOMAIN, TAG, 'emu forget peer password %{public}s', peerId);
  return reply(true, 'forget-password', '');
}

export function mainRemovePeer(id: string): void {
  hilog.info(DOMAIN, TAG, 'emu remove peer %{public}s', id);
}

export function runtimeGetServerConfig(): string {
  const readback: EmuServerReadback = {
    mode: 'custom',
    idServer: storedConfig.idServer ?? '',
    relayServer: storedConfig.relayServer ?? '',
    apiServer: storedConfig.apiServer ?? '',
    key: storedConfig.key ?? '',
    usingPublicServer: configMode === 'public'
  };
  if (configMode === 'driftRelay') {
    readback.relayServer = 'emu-drift.invalid:21117';
  } else if (configMode === 'driftKey') {
    readback.key = 'emu-drift-readback-key';
  }
  const response: EmuServerResponse = {
    ok: true,
    action: 'get_server_config',
    message: '',
    config: readback,
    usingPublicServer: readback.usingPublicServer
  };
  return JSON.stringify(response);
}

// ---- session ---------------------------------------------------------------------------

export function sessionAdd(sessionId: string, peerTarget: string, optionsJson: string): string {
  const session = new EmuSession();
  session.id = sessionId;
  session.scenario = scenarioOf(peerTarget);
  try {
    const options = JSON.parse(optionsJson) as EmuStartOptions;
    session.viewOnly = options.isViewOnly === true;
  } catch (error) {
    session.viewOnly = false;
  }
  sessions.set(sessionId, session);
  downCount = 0;
  upCount = 0;
  moveCount = 0;
  wheelCount = 0;
  keyCount = 0;
  textCount = 0;
  lastMoveLogAt = 0;
  hilog.info(DOMAIN, TAG, 'emu add scenario=%{public}s viewOnly=%{public}s', session.scenario,
    session.viewOnly ? 'true' : 'false');
  const response: EmuActionResponse = { ok: true, action: 'add', session: snapshot(session) };
  return JSON.stringify(response);
}

export function sessionStart(sessionId: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'start', '模拟：会话不存在');
  }
  if (session.scenario === '9') {
    hilog.info(DOMAIN, TAG, 'emu start refused scenario=9');
    return reply(false, 'start', '模拟：内核无法启动会话');
  }
  enqueueStart(session);
  hilog.info(DOMAIN, TAG, 'emu start scenario=%{public}s', session.scenario);
  const response: EmuActionResponse = { ok: true, action: 'start', session: snapshot(session) };
  return JSON.stringify(response);
}

export function sessionPollEvents(sessionId: string, limit: number): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    // A session the app already closed is not an error for the app: it polls until it stops.
    const unknown: EmuActionResponse = { ok: true, action: 'poll', events: [] };
    return JSON.stringify(unknown);
  }
  if (session.brokenAt > 0 && Date.now() >= session.brokenAt) {
    return reply(false, 'poll', '模拟：事件通道中断');
  }
  const now = Date.now();
  const capacity = Math.max(1, limit);
  const due: EmuEvent[] = [];
  const waiting: PendingEvent[] = [];
  for (const item of session.pending) {
    if (due.length < capacity && item.dueAt <= now) {
      due.push(item.event);
    } else {
      waiting.push(item);
    }
  }
  session.pending = waiting;
  const response: EmuActionResponse = {
    ok: true,
    action: 'poll',
    session: snapshot(session),
    events: due
  };
  return JSON.stringify(response);
}

export function sessionClose(sessionId: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(true, 'close', '');
  }
  sessions.delete(sessionId);
  hilog.info(DOMAIN, TAG,
    'emu close scenario=%{public}s down=%{public}d up=%{public}d move=%{public}d wheel=%{public}d key=%{public}d text=%{public}d',
    session.scenario, downCount, upCount, moveCount, wheelCount, keyCount, textCount);
  return reply(true, 'close', '');
}

export function sessionLogin(sessionId: string, loginJson: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'login', '模拟：会话不存在');
  }
  let password = '';
  try {
    const payload = JSON.parse(loginJson) as EmuLoginPayload;
    password = payload.password ?? '';
  } catch (error) {
    password = '';
  }
  session.passwordAttempts += 1;
  if (password.length === 0) {
    const retry: EmuEvent = {
      name: 'msgbox',
      type: 're-input-password',
      title: 'Password',
      text: '模拟：密码不能为空'
    };
    push(session, 300, retry);
    return reply(true, 'login', '');
  }
  if (session.scenario === '3' && session.passwordAttempts === 1) {
    const retry: EmuEvent = {
      name: 'msgbox',
      type: 're-input-password',
      title: 'Password',
      text: '模拟：密码不正确'
    };
    push(session, 300, retry);
    return reply(true, 'login', '');
  }
  if (session.scenario === '4') {
    const twoFactor: EmuEvent = {
      name: 'msgbox',
      type: 'input-2fa',
      title: 'Verification',
      text: '模拟：请输入六位验证码'
    };
    push(session, 300, twoFactor);
    return reply(true, 'login', '');
  }
  enqueueConnected(session, 300);
  return reply(true, 'login', '');
}

export function sessionSend2fa(sessionId: string, code: string, trustThisDevice: boolean): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, '2fa', '模拟：会话不存在');
  }
  if (!/^[0-9]{6}$/.test(code)) {
    hilog.info(DOMAIN, TAG, 'emu 2fa rejected length=%{public}d trust=%{public}s', code.length,
      trustThisDevice ? 'true' : 'false');
    return reply(false, '2fa', '模拟：验证码应为六位数字');
  }
  enqueueConnected(session, 300);
  return reply(true, '2fa', '');
}

// ---- picture ---------------------------------------------------------------------------

export function sessionBindSurface(sessionId: string, display: number, surfaceId: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'bind', '模拟：会话不存在');
  }
  // The stand-in has no renderer: the binding is recorded, the surface stays black.
  hilog.info(DOMAIN, TAG, 'emu bind display=%{public}d bound=%{public}s', display,
    surfaceId.length > 0 ? 'true' : 'false');
  return reply(true, 'bind', '');
}

export function sessionSetSize(sessionId: string, display: number, width: number, height: number): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'size', '模拟：会话不存在');
  }
  hilog.info(DOMAIN, TAG, 'emu size display=%{public}d width=%{public}d height=%{public}d', display, width, height);
  return reply(true, 'size', '');
}

export function runtimeGetSupportedPrivacyModeImpls(): string {
  return '[]';
}

export function sessionSetCustomFps(sessionId: string, fps: number): string {
  return reply(sessions.has(sessionId), 'fps', String(fps));
}

export function sessionNextRgba(sessionId: string, display: number): void {}

export function sessionTakeRgbaFrame(sessionId: string, display: number): Uint8Array {
  return new Uint8Array(0);
}

export function sessionGetRgbaSize(sessionId: string, display: number): number {
  return 0;
}

export function sessionRefresh(sessionId: string, display: number): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'refresh', '模拟：会话不存在');
  }
  hilog.info(DOMAIN, TAG, 'emu refresh display=%{public}d', display);
  return reply(true, 'refresh', '');
}

export function sessionGetRenderStats(sessionId: string, display: number): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return '{}';
  }
  return '{"latency_ms":40}';
}

export function sessionLockScreen(sessionId: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'lock', '模拟：会话不存在');
  }
  hilog.info(DOMAIN, TAG, 'emu lock screen');
  return reply(true, 'lock', '');
}

export function sessionTogglePrivacyMode(sessionId: string, implKey: string, on: boolean): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'privacy', '模拟：会话不存在');
  }
  hilog.info(DOMAIN, TAG, 'emu privacy impl=%{public}s on=%{public}s', implKey, on ? 'true' : 'false');
  return reply(true, 'privacy', '');
}

// ---- input -----------------------------------------------------------------------------

export function sessionInputKey(sessionId: string, keyJson: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'key', '模拟：会话不存在');
  }
  keyCount += 1;
  let name = '';
  let down = false;
  let press = false;
  try {
    const payload = JSON.parse(keyJson) as EmuKeyPayload;
    name = payload.name ?? '';
    down = payload.down === true;
    press = payload.press === true;
  } catch (error) {
    name = '';
  }
  hilog.info(DOMAIN, TAG, 'emu key name=%{public}s down=%{public}s press=%{public}s', name,
    down ? 'true' : 'false', press ? 'true' : 'false');
  return reply(true, 'key', '');
}

export function sessionInputString(sessionId: string, value: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'text', '模拟：会话不存在');
  }
  textCount += 1;
  // Only the length is logged: the text itself may be a password.
  hilog.info(DOMAIN, TAG, 'emu text length=%{public}d', value.length);
  return reply(true, 'text', '');
}

export function sessionSendMouse(sessionId: string, mouseJson: string): string {
  const session = sessions.get(sessionId);
  if (session === undefined) {
    return reply(false, 'mouse', '模拟：会话不存在');
  }
  let type = 'move';
  let buttons = '';
  let x = '';
  let y = '';
  try {
    const payload = JSON.parse(mouseJson) as EmuMousePayload;
    type = payload.type ?? 'move';
    buttons = payload.buttons ?? '';
    x = payload.x ?? '';
    y = payload.y ?? '';
  } catch (error) {
    type = 'invalid';
  }
  if (type === 'down') {
    downCount += 1;
  } else if (type === 'up') {
    upCount += 1;
  } else if (type === 'wheel') {
    wheelCount += 1;
  } else {
    moveCount += 1;
  }
  // Moves arrive many times per second; one line every 250 ms is enough to read the mapping.
  if (type !== 'move' || Date.now() - lastMoveLogAt >= 250) {
    lastMoveLogAt = Date.now();
    hilog.info(DOMAIN, TAG, 'emu mouse type=%{public}s buttons=%{public}s x=%{public}s y=%{public}s', type,
      buttons, x, y);
  }
  return reply(true, 'mouse', '');
}
