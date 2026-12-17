/**
 * Session orchestration: connect state machine, event polling, device list, server settings
 * and the input engine wiring. Pages call this; only the adapter touches the kernel.
 */
import { common } from '@kit.AbilityKit';
import { display } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ActionResponse, NativeEvent, SessionStartOptions } from '../adapter/NativeTypes';
import { RustDeskAdapter } from '../adapter/RustDeskAdapter';
import { InteractionEngine } from '../engine/InteractionEngine';
import type { SideKeyId } from '../engine/SideKeys';
import { ViewportModel } from '../engine/ViewportModel';
import {
  checkApiServer,
  checkServerAddress,
  checkServerKey,
  DEFAULT_ID_PORT,
  DEFAULT_RELAY_PORT,
  firstServerMismatch,
  serverIdentity
} from '../util/ServerAddress';
import type { ServerEndpoints } from '../util/ServerAddress';
import { parseTarget } from '../util/TargetParser';
import type { ParsedTarget } from '../util/TargetParser';
import { DeviceRecord, ServerConfigData, SessionInfo } from './Models';
import { LocalStore } from './Stores';

const DOMAIN = 0x0001;
const TAG = 'LingqiRemote';
const POLL_INTERVAL_MS = 50;
const POLL_LIMIT = 64;
const CONNECT_TIMEOUT_MS = 45000;
const ACTIVITY_TIMEOUT_MS = 120000;
/** How long a password or verification prompt may stay open before the session is dropped. */
const INPUT_WAIT_TIMEOUT_MS = 300000;
const MAX_POLL_FAILURES = 3;
const MAX_RENDER_LONG_EDGE = 1280;
const FALLBACK_REMOTE_WIDTH = 1920;
const FALLBACK_REMOTE_HEIGHT = 1080;

export type AppPhase = 'idle' | 'connecting' | 'authenticating' | 'connected' | 'failed';

/** Link quality for the on-screen signal bars: 0 = abnormal, 4 = strong. */
export interface SignalSample {
  level: number;
  label: string;
  latencyMs: number;
}

interface RenderStatsRaw {
  latency_ms?: number;
  latency?: number;
  delay?: number;
}

interface PeerActionStateRaw {
  hasStoredPassword?: boolean;
}

export interface AppListener {
  onPhaseChanged: (phase: AppPhase, status: string, error: string) => void;
  onPasswordRequired: (message: string, retry: boolean) => void;
  onTwoFactorRequired: (message: string) => void;
  onSessionReady: (info: SessionInfo) => void;
  onSessionEnded: (reason: string, unexpected: boolean, wasConnected: boolean) => void;
  onDevicesChanged: (devices: DeviceRecord[]) => void;
  onServerChanged: (config: ServerConfigData) => void;
  onControlPermissionChanged: (allowed: boolean) => void;
  onNotice: (message: string) => void;
  onCursorChanged?: () => void;
}

export type ViewportObserver = (zoom: number, panX: number, panY: number) => void;

/** One kernel cursor bitmap together with its own size and hotspot. */
class CursorBitmapEntry {
  pixelMap: image.PixelMap;
  width: number;
  height: number;
  hotX: number;
  hotY: number;
  inkWidth: number;
  inkHeight: number;
  inkPixels: number;
  textShape: boolean;

  constructor(pixelMap: image.PixelMap, width: number, height: number, hotX: number, hotY: number,
    inkWidth: number, inkHeight: number, inkPixels: number, textShape: boolean) {
    this.pixelMap = pixelMap;
    this.width = width;
    this.height = height;
    this.hotX = hotX;
    this.hotY = hotY;
    this.inkWidth = inkWidth;
    this.inkHeight = inkHeight;
    this.inkPixels = inkPixels;
    this.textShape = textShape;
  }
}

/** The display the kernel reports as current: its index and its rectangle in the peer's desktop space. */
class ChosenDisplay {
  index: number = 0;
  x: number = 0;
  y: number = 0;
  width: number = 0;
  height: number = 0;
}

function parseBoolean(value: string | undefined): boolean | undefined {
  if (value === undefined) {
    return undefined;
  }
  const normalized = value.trim().toLowerCase();
  if (normalized === 'true' || normalized === '1' || normalized === 'y' || normalized === 'on') {
    return true;
  }
  if (normalized === 'false' || normalized === '0' || normalized === 'n' || normalized === 'off') {
    return false;
  }
  return undefined;
}

export class AppController {
  private static shared: AppController | undefined = undefined;

  static get(): AppController {
    if (AppController.shared === undefined) {
      AppController.shared = new AppController();
    }
    return AppController.shared;
  }

  readonly adapter: RustDeskAdapter = new RustDeskAdapter();
  readonly viewport: ViewportModel = new ViewportModel();
  readonly engine: InteractionEngine;

  server: ServerConfigData = new ServerConfigData();
  devices: DeviceRecord[] = [];
  phase: AppPhase = 'idle';
  session: SessionInfo = new SessionInfo();
  initError: string = '';
  /** Non-blocking warning shown on the connect tab (for example a kernel-side server notice). */
  warning: string = '';
  /** Remote cursor bitmap (cached by kernel id) and its last reported position. */
  cursorPixelMap: image.PixelMap | undefined = undefined;
  cursorWidth: number = 0;
  cursorHeight: number = 0;
  cursorHotX: number = 0;
  cursorHotY: number = 0;
  cursorInkWidth: number = 0;
  cursorInkHeight: number = 0;
  cursorInkPixels: number = 0;
  cursorTextShape: boolean = false;
  remoteCursorKnown: boolean = false;
  remoteCursorX: number = 0;
  remoteCursorY: number = 0;
  private readonly cursorCache: Map<string, CursorBitmapEntry> = new Map<string, CursorBitmapEntry>();

  private readonly store: LocalStore = new LocalStore();
  private listener: AppListener | undefined = undefined;
  private viewportObserver: ViewportObserver | undefined = undefined;
  private pollTimer: number = -1;
  private started: boolean = false;
  private pollFailures: number = 0;
  private lastActivityAt: number = 0;
  private connectStartedAt: number = 0;
  private inputWaitStartedAt: number = 0;
  private controlAllowed: boolean = true;
  private closing: boolean = false;
  /** Owner preference: blank the peer's monitor while controlling it. Persisted locally. */
  privacyMode: boolean = true;
  /** Whether this session actually has privacy mode applied. */
  private privacyEnabled: boolean = false;
  /** Owner preference: lock the peer when a session is closed. Persisted locally. */
  lockOnDisconnect: boolean = true;
  private lastTarget: ParsedTarget | undefined = undefined;
  private lastMessage: string = '';
  private lastRenderRequestAt: number = 0;
  private deviceSequence: number = 0;

  private constructor() {
    this.engine = new InteractionEngine({
      sink: this.adapter,
      canSend: (): boolean => this.phase === 'connected' && this.controlAllowed,
      viewport: this.viewport,
      onViewportChange: (): void => {
        this.notifyViewport();
      }
    });
  }

  attach(listener: AppListener): void {
    this.listener = listener;
  }

  detach(): void {
    this.listener = undefined;
  }

  /** Stops everything this controller owns. Called when the root page goes away. */
  shutdown(): void {
    this.stopPolling();
    this.engine.releaseAll('leave');
    this.adapter.closeSession();
    this.session = new SessionInfo();
  }

  setViewportObserver(observer: ViewportObserver | undefined): void {
    this.viewportObserver = observer;
  }

  // ---- startup and settings ----------------------------------------------------------

  start(context: common.Context): void {
    if (this.started) {
      return;
    }
    this.started = true;
    if (!this.store.open(context)) {
      this.warning = '本地存储不可用：本次修改的设置和设备不会被保存。';
    }
    this.server = this.store.loadServer();
    this.devices = this.store.loadDevices();
    this.privacyMode = this.store.loadPrivacyMode();
    this.lockOnDisconnect = this.store.loadLockOnDisconnect();
    const init = this.adapter.init(context.filesDir, 'lingqiRemote');
    if (!init.ok) {
      this.initError = '远控内核初始化失败：' + init.message;
      hilog.error(DOMAIN, TAG, 'native runtime init failed');
      return;
    }
    // Push whatever the owner saved (or an empty custom config) so the kernel never keeps
    // a server of its own. An empty id server is refused by connect() until it is set.
    this.adapter.applyServerConfig(this.server.idServer, this.server.relayServer, this.server.apiServer, this.server.key);
    if (this.warning.length === 0) {
      this.refreshWarning();
    }
  }

  missingServerFields(): string[] {
    const missing: string[] = [];
    if (this.server.idServer.length === 0) {
      missing.push('ID 服务器');
    }
    if (this.server.relayServer.length === 0) {
      missing.push('中继服务器');
    }
    if (this.server.key.length === 0) {
      missing.push('服务器公钥');
    }
    return missing;
  }

  /** Returns an error text, or an empty string when the settings were saved. */
  saveServer(input: ServerConfigData): string {
    const idCheck = checkServerAddress(input.idServer, DEFAULT_ID_PORT, true, 'ID 服务器');
    if (!idCheck.ok) {
      return idCheck.error;
    }
    const relayCheck = checkServerAddress(input.relayServer, DEFAULT_RELAY_PORT, true, '中继服务器');
    if (!relayCheck.ok) {
      return relayCheck.error;
    }
    const keyCheck = checkServerKey(input.key);
    if (!keyCheck.ok) {
      return keyCheck.error;
    }
    const apiCheck = checkApiServer(input.apiServer);
    if (!apiCheck.ok) {
      return apiCheck.error;
    }

    const normalized = new ServerConfigData();
    normalized.idServer = idCheck.normalized;
    normalized.relayServer = relayCheck.normalized;
    normalized.apiServer = apiCheck.normalized;
    normalized.key = keyCheck.value;

    const applied = this.adapter.applyServerConfig(normalized.idServer, normalized.relayServer,
      normalized.apiServer, normalized.key);
    const expected: ServerEndpoints = {
      idServer: normalized.idServer,
      relayServer: normalized.relayServer,
      key: normalized.key
    };
    if (!applied.ok) {
      return '内核没有接受该服务器配置' + this.kernelDetail(applied.message) + '配置未保存，请核对地址、端口与公钥';
    }
    const mismatch = this.kernelMismatch(expected);
    if (mismatch.length > 0) {
      if (mismatch === 'public') {
        return '内核报告正在使用公共服务器，配置未保存；请在设置中填写自建服务器后重试';
      }
      return '内核回读的' + this.fieldLabel(mismatch) + '与填写不一致，配置未保存；请核对地址、端口与公钥';
    }
    if (!this.store.saveServer(normalized)) {
      return '保存失败：本地存储不可用，上一次有效配置已保留';
    }
    this.server = normalized;
    if (this.listener !== undefined) {
      this.listener.onServerChanged(normalized);
    }
    this.warning = keyCheck.warning;
    return '';
  }

  // ---- connecting --------------------------------------------------------------------

  /** Returns an error text, or an empty string when the attempt started. */
  connect(rawTarget: string, saved?: DeviceRecord): string {
    if (this.initError.length > 0) {
      return this.initError;
    }
    if (this.phase === 'connecting' || this.phase === 'authenticating') {
      return '正在连接，请稍候';
    }
    if (this.phase === 'connected') {
      return '已有活动会话，请先断开';
    }
    const parsed = parseTarget(saved !== undefined ? saved.value : rawTarget);
    if (parsed.kind === 'invalid') {
      return parsed.error;
    }
    // From here on the attempt belongs to this target, so saved-device checks never see a stale one.
    this.lastTarget = parsed;
    this.controlAllowed = true;
    if (parsed.kind === 'id') {
      const missing = this.missingServerFields();
      if (missing.length > 0) {
        return '请先设置 ' + missing.join('、');
      }
      const applied = this.adapter.applyServerConfig(this.server.idServer, this.server.relayServer,
        this.server.apiServer, this.server.key);
      const expected: ServerEndpoints = {
        idServer: this.server.idServer,
        relayServer: this.server.relayServer,
        key: this.server.key
      };
      if (!applied.ok) {
        return '内核没有接受已保存的服务器配置' + this.kernelDetail(applied.message) + '已阻止按 ID 连接，请重新保存设置并核对地址、端口与公钥';
      }
      const mismatch = this.kernelMismatch(expected);
      if (mismatch.length > 0) {
        if (mismatch === 'public') {
          return '内核报告正在使用公共服务器，已阻止按 ID 连接；请在设置中填写自建服务器';
        }
        return '内核回读的' + this.fieldLabel(mismatch) + '与已保存的不一致，已阻止按 ID 连接；请重新保存设置并核对地址、端口与公钥';
      }
    }
    const options: SessionStartOptions = {
      password: '',
      forceRelay: false,
      isFileTransfer: false,
      isViewCamera: false,
      isViewOnly: false
    };
    const added = this.adapter.addSession(parsed.value, options);
    if (!added.ok) {
      this.adapter.closeSession();
      return this.failureText('无法创建会话', added, parsed);
    }
    const started = this.adapter.startSession();
    if (!started.ok) {
      this.adapter.closeSession();
      return this.failureText('无法启动会话', started, parsed);
    }
    this.lastTarget = parsed;
    this.lastMessage = '';
    this.pollFailures = 0;
    this.closing = false;
    this.connectStartedAt = Date.now();
    this.lastActivityAt = Date.now();
    this.session = new SessionInfo();
    this.viewport.resetZoom();
    this.setPhase('connecting', '正在连接 ' + parsed.display, '');
    this.startPolling();
    return '';
  }

  cancelConnect(): void {
    if (this.phase !== 'connecting' && this.phase !== 'authenticating') {
      return;
    }
    this.stopPolling();
    this.engine.releaseAll('cancel');
    this.adapter.closeSession();
    this.setPhase('idle', '', '');
  }

  /**
   * The password is forwarded to the kernel and never stored by this app. With remember the kernel
   * keeps it in its own encrypted store, the same way the official client's "remember password" does.
   */
  submitPassword(password: string, remember: boolean): string {
    if (this.phase !== 'authenticating' && this.phase !== 'connecting') {
      return '当前没有等待验证的连接';
    }
    if (password.length === 0) {
      return '请输入密码';
    }
    const response = this.adapter.login(password, remember);
    if (!response.ok) {
      return '密码提交失败：' + (response.message ?? '未知错误');
    }
    // The wait for the kernel starts now, so the connect and inactivity windows start again too.
    this.connectStartedAt = Date.now();
    this.lastActivityAt = Date.now();
    this.setPhase('connecting', '正在验证密码', '');
    return '';
  }

  submitTwoFactor(code: string): string {
    if (this.phase !== 'authenticating' && this.phase !== 'connecting') {
      return '当前没有等待验证的连接';
    }
    if (code.trim().length === 0) {
      return '请输入验证码';
    }
    const response = this.adapter.sendTwoFactor(code.trim());
    if (!response.ok) {
      return '验证码提交失败：' + (response.message ?? '未知错误');
    }
    // The wait for the kernel starts now, so the connect and inactivity windows start again too.
    this.connectStartedAt = Date.now();
    this.lastActivityAt = Date.now();
    this.setPhase('connecting', '正在验证验证码', '');
    return '';
  }

  /** lockRemote is false when the owner is only refreshing the session, not leaving the peer. */
  disconnect(lockRemote: boolean = true): void {
    if (this.phase !== 'connected' && this.phase !== 'connecting' && this.phase !== 'authenticating') {
      return;
    }
    const wasConnected = this.phase === 'connected';
    this.closing = true;
    this.stopPolling();
    // Release held keys while the session can still carry them.
    this.engine.releaseAll('leave');
    if (wasConnected) {
      // Lock the peer and restore its monitor while the session still exists, then close shortly after.
      this.lockAndRestoreRemote(lockRemote);
    }
    const sessionId = this.adapter.detachSession();
    if (wasConnected) {
      setTimeout((): void => {
        this.adapter.closeSessionById(sessionId);
      }, 600);
    } else {
      this.adapter.closeSessionById(sessionId);
    }
    this.clearCursor();
    this.session = new SessionInfo();
    this.viewport.resetZoom();
    this.closing = false;
    this.setPhase('idle', '', '');
    if (this.listener !== undefined) {
      this.listener.onSessionEnded('已断开连接', false, wasConnected);
    }
  }

  /** Blank the peer's monitor while controlling it; unsupported peers keep their screen on. */
  private applyPrivacyMode(): void {
    this.privacyEnabled = false;
    if (!this.privacyMode) {
      // Clear any privacy mode a previous, abnormally ended session may have left on the peer.
      this.adapter.setPrivacyMode(false);
      return;
    }
    const result = this.adapter.setPrivacyMode(true);
    if (result.ok) {
      this.privacyEnabled = true;
      return;
    }
    this.notice('未能关闭被控端显示器：' + (result.message ?? '远端不支持'));
  }

  /**
   * Owner-facing privacy switch. Takes effect immediately on a live session and is
   * remembered for the next one. Returns an error message for the UI, or an empty string.
   */
  setPrivacyMode(on: boolean): string {
    this.privacyMode = on;
    this.store.savePrivacyMode(on);
    if (this.phase !== 'connected') {
      return '';
    }
    if (on) {
      if (this.privacyEnabled) {
        return '';
      }
      const result = this.adapter.setPrivacyMode(true);
      if (!result.ok) {
        this.privacyMode = false;
        this.store.savePrivacyMode(false);
        return '未能关闭被控端显示器：' + (result.message ?? '远端不支持');
      }
      this.privacyEnabled = true;
      return '';
    }
    if (!this.privacyEnabled) {
      return '';
    }
    const result = this.adapter.setPrivacyMode(false);
    if (!result.ok) {
      return '未能恢复被控端显示器：' + (result.message ?? '远端不支持');
    }
    this.privacyEnabled = false;
    return '';
  }

  setLockOnDisconnect(on: boolean): void {
    this.lockOnDisconnect = on;
    this.store.saveLockOnDisconnect(on);
  }

  private lockAndRestoreRemote(lockRemote: boolean): void {
    if (lockRemote && this.lockOnDisconnect) {
      const locked = this.adapter.lockScreen();
      if (!locked.ok) {
        this.notice('未能锁定被控端：' + (locked.message ?? '远端不支持'));
      }
    }
    if (this.privacyEnabled) {
      this.adapter.setPrivacyMode(false);
      this.privacyEnabled = false;
    }
  }

  // ---- control page ------------------------------------------------------------------

  bindSurface(surfaceId: string, viewWidth: number, viewHeight: number): void {
    if (this.phase !== 'connected' || surfaceId.length === 0) {
      return;
    }
    this.viewport.setViewSize(viewWidth, viewHeight);
    const bound = this.adapter.bindSurface(this.session.display, surfaceId);
    if (!bound.ok) {
      this.notice('画面绑定失败：' + (bound.message ?? ''));
    }
    this.adapter.setShowRemoteCursor(true);
    this.requestRenderSize();
    this.adapter.refresh(this.session.display);
  }

  updateViewSize(viewWidth: number, viewHeight: number): void {
    if (Math.abs(viewWidth - this.viewport.viewW) < 0.5 && Math.abs(viewHeight - this.viewport.viewH) < 0.5) {
      return;
    }
    this.engine.releaseAll('rotate');
    this.viewport.setViewSize(viewWidth, viewHeight);
    this.notifyViewport();
    this.requestRenderSize();
  }

  unbindSurface(): void {
    if (this.phase !== 'connected') {
      return;
    }
    this.adapter.bindSurface(this.session.display, '');
  }

  onBackground(): void {
    this.engine.releaseAll('background');
  }

  /** Used by the soft keyboard for keys that have no text form. Touch id -1 is never a finger. */
  tapSideKey(keyId: SideKeyId): void {
    this.engine.sideKeyDown(keyId, -1);
    this.engine.sideKeyUp(keyId, -1, true);
  }

  sendText(text: string): void {
    this.engine.sendText(text);
  }

  // ---- saved devices -----------------------------------------------------------------

  isTargetSaved(): boolean {
    const target = this.lastTarget;
    if (target === undefined || target.kind === 'invalid') {
      return false;
    }
    const identity = target.kind === 'id' ? serverIdentity(this.server.idServer, this.server.key) : '';
    return this.findDevice(target, identity) !== undefined;
  }

  saveDevice(alias: string): string {
    const target = this.lastTarget;
    if (target === undefined || target.kind === 'invalid') {
      return '没有可保存的连接目标';
    }
    const identity = target.kind === 'id' ? serverIdentity(this.server.idServer, this.server.key) : '';
    const trimmed = alias.trim();
    const existing = this.findDevice(target, identity);
    if (existing !== undefined) {
      if (trimmed.length > 0 && existing.alias !== trimmed) {
        existing.alias = trimmed;
        this.persistDevices();
      }
      return '';
    }
    const record = new DeviceRecord();
    this.deviceSequence += 1;
    record.id = 'dev-' + Date.now().toString(36) + '-' + this.deviceSequence.toString();
    record.alias = trimmed;
    record.kind = target.kind;
    record.value = target.value;
    record.display = target.display;
    record.serverIdentity = identity;
    record.savedAt = Date.now();
    this.devices.push(record);
    this.persistDevices();
    return '';
  }

  renameDevice(id: string, alias: string): void {
    for (let index = 0; index < this.devices.length; index++) {
      if (this.devices[index].id === id) {
        this.devices[index].alias = alias.trim();
        this.persistDevices();
        return;
      }
    }
  }

  removeDevice(id: string): void {
    const kept: DeviceRecord[] = [];
    for (let index = 0; index < this.devices.length; index++) {
      const device = this.devices[index];
      if (device.id === id) {
        // The kernel keeps its own peer record and saved password; drop both with the card.
        if (device.kind === 'id') {
          this.adapter.forgetPeer(device.value);
        }
      } else {
        kept.push(device);
      }
    }
    this.devices = kept;
    this.persistDevices();
  }

  /**
   * Saved devices that are ready to connect with one tap: the kernel still holds their password
   * and they belong to the current server. Network reachability is not exposed by the HAR.
   */
  readyDevices(): string[] {
    const identity = serverIdentity(this.server.idServer, this.server.key);
    const ready: string[] = [];
    for (let index = 0; index < this.devices.length; index++) {
      const device = this.devices[index];
      if (device.kind !== 'id' || device.serverIdentity !== identity) {
        continue;
      }
      const raw = this.adapter.getPeerActionState(device.value);
      if (raw.length === 0) {
        continue;
      }
      try {
        const state = JSON.parse(raw) as PeerActionStateRaw;
        if (state.hasStoredPassword === true) {
          ready.push(device.id);
        }
      } catch (error) {
      }
    }
    return ready;
  }

  /** True when a saved id was stored under a different server identity than the current one. */
  savedDeviceNeedsConfirmation(device: DeviceRecord): boolean {
    return device.kind === 'id' && device.serverIdentity !== serverIdentity(this.server.idServer, this.server.key);
  }

  // ---- internals ---------------------------------------------------------------------

  private findDevice(target: ParsedTarget, identity: string): DeviceRecord | undefined {
    for (let index = 0; index < this.devices.length; index++) {
      const device = this.devices[index];
      if (device.kind === target.kind && device.value === target.value && device.serverIdentity === identity) {
        return device;
      }
    }
    return undefined;
  }

  private persistDevices(): void {
    if (!this.store.saveDevices(this.devices)) {
      this.warning = '本地存储不可用：设备列表未能保存。';
    }
    if (this.listener !== undefined) {
      this.listener.onDevicesChanged(this.devices.slice());
    }
  }

  private failureText(prefix: string, response: ActionResponse, target: ParsedTarget): string {
    const detail = response.message !== undefined && response.message.trim().length > 0 ? response.message.trim() : '未知错误';
    if (target.kind === 'ip') {
      return prefix + '：' + detail + '。按地址直连要求被控端已开启直接 IP 访问且网络可达。';
    }
    return prefix + '：' + detail;
  }

  /**
   * Fails closed. The kernel's own usingPublicServer flag is not trusted: the upstream client
   * hard-codes it to false, so the read-back server has to equal what the owner saved.
   * Returns '' when the read-back matches, 'public' when the kernel reports a public server,
   * or the name of the first field that differs.
   */
  private kernelMismatch(expected: ServerEndpoints): string {
    const native = this.adapter.readServerConfig();
    if (native.usingPublicServer) {
      return 'public';
    }
    const reported: ServerEndpoints = {
      idServer: native.idServer,
      relayServer: native.relayServer,
      key: native.key
    };
    return firstServerMismatch(reported, expected);
  }

  private kernelReports(expected: ServerEndpoints): boolean {
    return this.kernelMismatch(expected).length === 0;
  }

  private fieldLabel(field: string): string {
    if (field === 'idServer') {
      return 'ID 服务器';
    }
    if (field === 'relayServer') {
      return '中继服务器';
    }
    if (field === 'key') {
      return '服务器公钥';
    }
    return '服务器';
  }

  /** The kernel's own reason, shortened so one bad field cannot flood the settings page. */
  private kernelDetail(message: string): string {
    const detail = message.trim();
    if (detail.length === 0) {
      return '（内核未说明原因）。';
    }
    const short = detail.length > 120 ? detail.substring(0, 120) + '…' : detail;
    return '：' + short + '。';
  }

  private refreshWarning(): void {
    const native = this.adapter.readServerConfig();
    if (native.usingPublicServer) {
      this.warning = '内核报告正在使用公共服务器：按 ID 连接已被阻止，请先在设置中填写自建服务器。';
      return;
    }
    if (this.missingServerFields().length > 0) {
      return;
    }
    const expected: ServerEndpoints = {
      idServer: this.server.idServer,
      relayServer: this.server.relayServer,
      key: this.server.key
    };
    if (!this.kernelReports(expected)) {
      this.warning = '内核回读的服务器与已保存的不一致：按 ID 连接会被阻止，请重新保存设置。';
    }
  }

  private setPhase(phase: AppPhase, status: string, error: string): void {
    if (this.phase !== phase) {
      hilog.info(DOMAIN, TAG, 'phase=%{public}s', phase);
    }
    this.phase = phase;
    if (this.listener !== undefined) {
      this.listener.onPhaseChanged(phase, status, error);
    }
  }

  private setControlAllowed(allowed: boolean): void {
    this.controlAllowed = allowed;
    this.adapter.setControlAllowed(allowed);
    if (!allowed) {
      this.engine.releaseAll('cancel');
    }
    if (this.listener !== undefined) {
      this.listener.onControlPermissionChanged(allowed);
    }
  }

  private notice(message: string): void {
    if (this.listener !== undefined) {
      this.listener.onNotice(message);
    }
  }

  private notifyViewport(): void {
    if (this.viewportObserver !== undefined) {
      this.viewportObserver(this.viewport.zoom, this.viewport.panX, this.viewport.panY);
    }
    if (this.phase === 'connected' && Date.now() - this.lastRenderRequestAt > 500) {
      this.requestRenderSize();
    }
  }

  /** Estimated link quality. Kernel render stats win; recent event activity is the fallback. */
  sampleSignal(): SignalSample {
    const sample: SignalSample = { level: 0, label: '离线', latencyMs: -1 };
    if (this.phase !== 'connected') {
      return sample;
    }
    let latency = -1;
    const raw = this.adapter.getRenderStats(this.session.display);
    if (raw.length > 0) {
      try {
        const stats = JSON.parse(raw) as RenderStatsRaw;
        if (typeof stats.latency_ms === 'number') {
          latency = stats.latency_ms;
        } else if (typeof stats.latency === 'number') {
          latency = stats.latency;
        } else if (typeof stats.delay === 'number') {
          latency = stats.delay;
        }
      } catch (error) {
        latency = -1;
      }
    }
    if (latency >= 0) {
      sample.latencyMs = latency;
    }
    if (latency >= 0) {
      if (latency <= 80) {
        sample.level = 4;
        sample.label = '信号强';
      } else if (latency <= 150) {
        sample.level = 3;
        sample.label = '信号中等';
      } else if (latency <= 300) {
        sample.level = 2;
        sample.label = '信号弱';
      } else {
        sample.level = 1;
        sample.label = '信号很弱';
      }
      return sample;
    }
    if (this.pollFailures > 0) {
      sample.level = 1;
      sample.label = '信号弱';
      return sample;
    }
    const idle = Date.now() - this.lastActivityAt;
    if (idle < 5000) {
      sample.level = 4;
      sample.label = '信号强';
    } else if (idle < 15000) {
      sample.level = 3;
      sample.label = '信号中等';
    } else {
      sample.level = 2;
      sample.label = '信号弱';
    }
    return sample;
  }

  private requestRenderSize(): void {
    if (this.phase !== 'connected' || this.session.remoteWidth <= 0 || this.session.remoteHeight <= 0) {
      return;
    }
    let density = 1;
    try {
      density = display.getDefaultDisplaySync().densityPixels;
    } catch (error) {
      density = 1;
    }
    let width = this.session.remoteWidth * this.viewport.scale * density;
    let height = this.session.remoteHeight * this.viewport.scale * density;
    const longEdge = Math.max(width, height);
    if (longEdge > MAX_RENDER_LONG_EDGE) {
      const factor = MAX_RENDER_LONG_EDGE / longEdge;
      width *= factor;
      height *= factor;
    }
    this.lastRenderRequestAt = Date.now();
    this.adapter.requestRenderSize(this.session.display, Math.max(Math.round(width), 16), Math.max(Math.round(height), 16));
  }

  private startPolling(): void {
    this.stopPolling();
    this.pollTimer = setInterval((): void => {
      this.pollOnce();
    }, POLL_INTERVAL_MS);
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  /** True once the session left the active phases. A method keeps the narrowing inside pollOnce from hiding it. */
  private isSessionOver(): boolean {
    return this.phase === 'idle' || this.phase === 'failed';
  }

  private pollOnce(): void {
    if (this.phase !== 'connecting' && this.phase !== 'authenticating' && this.phase !== 'connected') {
      this.stopPolling();
      return;
    }
    const now = Date.now();
    if (this.phase === 'authenticating') {
      // The kernel stays silent while the owner types a password or a code, so only a generous cap applies.
      if (now - this.inputWaitStartedAt > INPUT_WAIT_TIMEOUT_MS) {
        this.failConnect('等待输入超时，连接已取消');
        return;
      }
    } else if (this.phase === 'connecting' && now - this.connectStartedAt > CONNECT_TIMEOUT_MS) {
      this.failConnect('连接超时：请确认目标在线、服务器配置正确，或稍后重试');
      return;
    } else if (this.phase !== 'connected' && now - this.lastActivityAt > ACTIVITY_TIMEOUT_MS) {
      this.failConnect('长时间没有收到远端响应，连接已中止');
      return;
    }
    const response = this.adapter.poll(POLL_LIMIT);
    if (!response.ok) {
      this.pollFailures += 1;
      if (this.pollFailures >= MAX_POLL_FAILURES) {
        this.endSession(this.lastMessage.length > 0 ? this.lastMessage : '连接通道已断开', !this.closing);
      }
      return;
    }
    this.pollFailures = 0;
    const events = response.events;
    if (events === undefined) {
      return;
    }
    for (let index = 0; index < events.length; index++) {
      this.handleEvent(events[index]);
      if (this.isSessionOver()) {
        return;
      }
    }
  }

  private handleEvent(event: NativeEvent): void {
    this.lastActivityAt = Date.now();
    const name = event.name;
    if (name === 'close') {
      this.endSession(this.lastMessage.length > 0 ? this.lastMessage : '远端连接已结束', !this.closing);
      return;
    }
    if (name === 'connection_ready') {
      this.session.secure = parseBoolean(event.secure) === true;
      this.session.direct = parseBoolean(event.direct) === true;
      this.session.streamType = event.stream_type ?? '';
      if (this.phase !== 'connected') {
        this.setPhase('connecting', '安全通道已建立，正在读取远端信息', '');
      }
      return;
    }
    if (name === 'peer_info' || name === 'sync_peer_info') {
      this.onPeerInfo(event);
      return;
    }
    if (name === 'permission') {
      const keyboard = parseBoolean(event.keyboard);
      if (keyboard !== undefined) {
        this.setControlAllowed(keyboard);
      }
      return;
    }
    if (name === 'msgbox') {
      this.onMessageBox(event);
      return;
    }
    if (name === 'cursor_position') {
      this.updateRemoteCursor(event);
      return;
    }
    if (name === 'cursor_data') {
      this.updateCursorBitmap(event);
      return;
    }
    if (name === 'cursor_id') {
      this.switchCursorBitmap(event);
    }
  }

  private updateRemoteCursor(event: NativeEvent): void {
    const x = Number(event.x ?? '');
    const y = Number(event.y ?? '');
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      return;
    }
    this.remoteCursorX = x;
    this.remoteCursorY = y;
    this.remoteCursorKnown = true;
    hilog.info(DOMAIN, TAG, 'cursor pos x=%{public}d y=%{public}d', Math.round(x), Math.round(y));
    this.notifyCursor();
  }

  private updateCursorBitmap(event: NativeEvent): void {
    const id = event.id ?? '';
    const width = Number(event.width ?? '0');
    const height = Number(event.height ?? '0');
    const raw = event.colors ?? '';
    if (width <= 0 || height <= 0 || raw.length === 0) {
      return;
    }
    let colors: number[] = [];
    try {
      colors = JSON.parse(raw) as number[];
    } catch (error) {
      return;
    }
    const expected = width * height * 4;
    if (!Array.isArray(colors) || colors.length < expected) {
      return;
    }
    const buffer = new ArrayBuffer(expected);
    const rgba = new Uint8Array(buffer);
    let minX = width;
    let minY = height;
    let maxX = -1;
    let maxY = -1;
    let inkPixels = 0;
    let rowLeft: number[] = [];
    let rowRight: number[] = [];
    for (let y = 0; y < height; y++) {
      rowLeft.push(width);
      rowRight.push(-1);
    }
    for (let index = 0; index < expected; index++) {
      const value = Number(colors[index]) & 0xFF;
      rgba[index] = value;
      if ((index & 3) === 3 && value > 0) {
        inkPixels += 1;
        const pixel = (index - 3) / 4;
        const px = pixel % width;
        const py = Math.trunc(pixel / width);
        if (px < minX) {
          minX = px;
        }
        if (px > maxX) {
          maxX = px;
        }
        if (py < minY) {
          minY = py;
        }
        if (py > maxY) {
          maxY = py;
        }
      }
    }
    const inkWidth = maxX >= minX ? maxX - minX + 1 : 0;
    const inkHeight = maxY >= minY ? maxY - minY + 1 : 0;
    let widest = 0;
    let middleWidest = 0;
    let topWidest = 0;
    let bottomWidest = 0;
    const midStart = Math.trunc(minY + inkHeight * 0.3);
    const midEnd = Math.trunc(minY + inkHeight * 0.7);
    const topEnd = minY + inkHeight * 0.2;
    const bottomStart = minY + inkHeight * 0.8;
    for (let y = 0; y < height; y++) {
      if (rowRight[y] < rowLeft[y]) {
        continue;
      }
      const rowWidth = rowRight[y] - rowLeft[y] + 1;
      if (rowWidth > widest) {
        widest = rowWidth;
      }
      if (y >= midStart && y < midEnd && rowWidth > middleWidest) {
        middleWidest = rowWidth;
      }
      if (y >= minY && y < topEnd && rowWidth > topWidest) {
        topWidest = rowWidth;
      }
      if (y >= bottomStart && y < minY + inkHeight && rowWidth > bottomWidest) {
        bottomWidest = rowWidth;
      }
    }
    // I-beams are H-shaped: a thin stem in the middle and wide bars near top/bottom.
    const textShape = widest > 0 && inkHeight >= 10
      && middleWidest <= widest * 0.55
      && (topWidest >= widest * 0.6 || bottomWidest >= widest * 0.6);
    const options: image.InitializationOptions = {
      editable: false,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      size: { width: width, height: height },
      alphaType: image.AlphaType.UNPREMUL
    };
    image.createPixelMap(buffer, options)
      .then((pixelMap: image.PixelMap): void => {
        const entry = new CursorBitmapEntry(pixelMap, width, height, Number(event.hotx ?? '0'), Number(event.hoty ?? '0'),
          inkWidth, inkHeight, inkPixels, textShape);
        const previous = id.length > 0 ? this.cursorCache.get(id) : undefined;
        if (id.length > 0) {
          this.cursorCache.set(id, entry);
        }
        this.cursorPixelMap = pixelMap;
        this.cursorWidth = entry.width;
        this.cursorHeight = entry.height;
        this.cursorHotX = entry.hotX;
        this.cursorHotY = entry.hotY;
        this.cursorInkWidth = entry.inkWidth;
        this.cursorInkHeight = entry.inkHeight;
        this.cursorInkPixels = entry.inkPixels;
        this.cursorTextShape = entry.textShape;
        hilog.info(DOMAIN, TAG, 'cursor data id=%{public}s size=%{public}dx%{public}d', id, width, height);
        if (previous !== undefined && previous.pixelMap !== pixelMap) {
          previous.pixelMap.release().catch((): void => {
          });
        }
        this.notifyCursor();
      })
      .catch((): void => {
      });
  }

  /** cursor_id only names a bitmap the kernel already sent; without the cache the shape sticks. */
  private switchCursorBitmap(event: NativeEvent): void {
    const id = event.id ?? '';
    if (id.length === 0) {
      return;
    }
    const cached = this.cursorCache.get(id);
    hilog.info(DOMAIN, TAG, 'cursor id=%{public}s cached=%{public}s', id, cached === undefined ? 'false' : 'true');
    if (cached === undefined) {
      return;
    }
    this.cursorPixelMap = cached.pixelMap;
    this.cursorWidth = cached.width;
    this.cursorHeight = cached.height;
    this.cursorHotX = cached.hotX;
    this.cursorHotY = cached.hotY;
    this.cursorInkWidth = cached.inkWidth;
    this.cursorInkHeight = cached.inkHeight;
    this.cursorInkPixels = cached.inkPixels;
    this.cursorTextShape = cached.textShape;
    this.notifyCursor();
  }

  private notifyCursor(): void {
    if (this.listener !== undefined && this.listener.onCursorChanged !== undefined) {
      this.listener.onCursorChanged();
    }
  }

  /** Tall, narrow cursor bitmaps are I-beams, i.e. the remote pointer is over an editable field. */
  isTextCursor(): boolean {
    // The kernel draws every shape on a square canvas, so classify by ink structure instead of size.
    // An I-beam is H-shaped; a very thin ink box is accepted as a fallback.
    if (this.cursorTextShape) {
      return true;
    }
    if (this.cursorInkWidth <= 0 || this.cursorInkHeight < 12) {
      return false;
    }
    const fill = this.cursorInkPixels / (this.cursorInkWidth * this.cursorInkHeight);
    // Very narrow and sparse ink is also an I-beam even if the H bars are too faint to strip out.
    return this.cursorInkWidth <= this.cursorInkHeight * 0.62 && fill <= 0.6;
  }

  private clearCursor(): void {
    this.cursorPixelMap = undefined;
    this.cursorCache.forEach((entry: CursorBitmapEntry): void => {
      entry.pixelMap.release().catch((): void => {
      });
    });
    this.cursorCache.clear();
    this.cursorWidth = 0;
    this.cursorHeight = 0;
    this.cursorHotX = 0;
    this.cursorHotY = 0;
    this.cursorInkWidth = 0;
    this.cursorInkHeight = 0;
    this.cursorInkPixels = 0;
    this.cursorTextShape = false;
    this.remoteCursorKnown = false;
  }

  private onPeerInfo(event: NativeEvent): void {
    const info = this.session;
    if (event.hostname !== undefined && event.hostname.length > 0) {
      info.hostname = event.hostname;
    }
    if (event.platform !== undefined) {
      info.platform = event.platform;
    }
    if (event.version !== undefined) {
      info.version = event.version;
    }
    const chosen = this.pickDisplay(event);
    if (chosen !== undefined) {
      info.display = chosen.index;
      info.remoteWidth = chosen.width;
      info.remoteHeight = chosen.height;
      info.remoteSizeKnown = true;
      this.viewport.setRemoteSize(chosen.width, chosen.height, chosen.x, chosen.y);
    } else {
      info.remoteWidth = FALLBACK_REMOTE_WIDTH;
      info.remoteHeight = FALLBACK_REMOTE_HEIGHT;
      info.remoteSizeKnown = false;
      this.viewport.setRemoteSize(info.remoteWidth, info.remoteHeight);
    }
    // The kernel owns the truth for the new session: adopt its fresh value instead of the previous session's.
    this.setControlAllowed(this.adapter.inputAllowed);
    this.lastMessage = '';
    this.setPhase('connected', '已连接', '');
    this.applyPrivacyMode();
    this.adapter.requestVideoFps(60);
    if (this.listener !== undefined) {
      this.listener.onSessionReady(info);
    }
  }

  private pickDisplay(event: NativeEvent): ChosenDisplay | undefined {
    const displays = this.adapter.parseDisplays(event.displays);
    if (displays.length === 0) {
      return undefined;
    }
    const current = Number(event.current_display ?? '0');
    const index = Number.isInteger(current) && current >= 0 && current < displays.length ? current : 0;
    const chosen = new ChosenDisplay();
    chosen.index = index;
    chosen.x = displays[index].x;
    chosen.y = displays[index].y;
    chosen.width = displays[index].width;
    chosen.height = displays[index].height;
    return chosen;
  }

  private onMessageBox(event: NativeEvent): void {
    const type = event.type ?? '';
    const title = event.title ?? '';
    const text = event.text ?? '';
    const message = title.length > 0 ? title + '：' + text : text;
    if (type === 'input-password' || type === 're-input-password') {
      if (this.phase === 'connected') {
        // A prompt that arrives after authentication is stale; never reopen the dialog for it.
        return;
      }
      this.lastMessage = message;
      this.inputWaitStartedAt = Date.now();
      this.setPhase('authenticating', '等待密码验证', '');
      if (this.listener !== undefined) {
        this.listener.onPasswordRequired(message, type === 're-input-password');
      }
      return;
    }
    if (type === 'input-2fa') {
      this.lastMessage = message;
      this.inputWaitStartedAt = Date.now();
      if (this.listener !== undefined) {
        this.listener.onTwoFactorRequired(message);
      }
      return;
    }
    if (message.length > 0) {
      this.lastMessage = message;
    }
    if (this.phase === 'connected') {
      if (title.trim() === 'Connection Error') {
        // The kernel lost the transport mid-session; end it as unexpected so the page can reconnect.
        this.endSession(message.length > 0 ? message : '连接异常', true);
        return;
      }
      // Informational during a session (waiting for the first frame, relay hints).
      if (message.length > 0) {
        this.notice(message);
      }
      return;
    }
    if (title.trim() === 'Connection Error') {
      this.failConnect(message.length > 0 ? message : '连接失败');
      return;
    }
    if (this.phase === 'connecting' && message.length > 0) {
      this.setPhase('connecting', message, '');
    }
  }

  private failConnect(reason: string): void {
    this.stopPolling();
    this.engine.releaseAll('disconnect');
    this.adapter.closeSession();
    this.session = new SessionInfo();
    this.closing = false;
    this.setPhase('failed', '', reason);
    if (this.listener !== undefined) {
      this.listener.onSessionEnded(reason, false, false);
    }
  }

  private endSession(reason: string, unexpected: boolean): void {
    const wasConnected = this.phase === 'connected';
    this.stopPolling();
    this.engine.releaseAll('disconnect');
    if (this.privacyEnabled) {
      this.adapter.setPrivacyMode(false);
      this.privacyEnabled = false;
    }
    this.adapter.closeSession();
    this.clearCursor();
    this.session = new SessionInfo();
    this.viewport.resetZoom();
    this.closing = false;
    if (wasConnected) {
      this.setPhase('idle', '', '');
    } else {
      this.setPhase('failed', '', reason);
    }
    if (this.listener !== undefined) {
      this.listener.onSessionEnded(reason, unexpected, wasConnected);
    }
  }
}
