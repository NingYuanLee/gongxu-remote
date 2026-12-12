/**
 * The only module that talks to the native HAR. It hides the kernel's JSON shapes and
 * never decides input semantics: it receives logical events from the interaction engine
 * and translates them to native payloads.
 */
import {
  buildMarker,
  nativeVersion,
  runtimeGetServerConfig,
  runtimeInit,
  runtimeSetServerConfig,
  sessionAdd,
  sessionBindSurface,
  sessionClose,
  sessionInputKey,
  sessionInputString,
  sessionLogin,
  sessionPollEvents,
  sessionRefresh,
  sessionSend2fa,
  sessionSendMouse,
  sessionSetSize,
  sessionStart
} from 'rustdesk-ohrs';
import type {
  InputSink,
  KeyDownEvent,
  KeyPressEvent,
  KeyUpEvent,
  LogicalInputEvent,
  Modifiers,
  PointerDownEvent,
  PointerMoveEvent,
  PointerUpEvent,
  TextEvent,
  WheelEvent
} from '../engine/InputTypes';
import {
  ActionResponse,
  InitResponse,
  PeerDisplayInfo,
  ServerConfigEnvelope,
  SessionStartOptions
} from './NativeTypes';

export class InitResult {
  ok: boolean = false;
  message: string = '';
  nativeVersion: string = '';
  buildMarker: string = '';
}

export class ServerConfigResult {
  ok: boolean = false;
  message: string = '';
  idServer: string = '';
  relayServer: string = '';
  apiServer: string = '';
  key: string = '';
  usingPublicServer: boolean = false;
}

class ServerConfigPayload {
  mode: string = 'custom';
  idServer: string = '';
  relayServer: string = '';
  apiServer: string = '';
  key: string = '';
}

class KeyPayload {
  name: string;
  down: boolean;
  press: boolean;
  alt: boolean;
  ctrl: boolean;
  shift: boolean;
  command: boolean;

  constructor(name: string, down: boolean, press: boolean, alt: boolean, ctrl: boolean, shift: boolean, command: boolean) {
    this.name = name;
    this.down = down;
    this.press = press;
    this.alt = alt;
    this.ctrl = ctrl;
    this.shift = shift;
    this.command = command;
  }
}

class MousePayload {
  type?: string;
  buttons?: string;
  x?: string;
  y?: string;
}

export class RustDeskAdapter implements InputSink {
  private activeSessionId: string = '';
  private controlAllowed: boolean = false;
  private sequence: number = 0;
  /** Number of native input calls that threw. Surfaced by the UI as a status hint, never logged. */
  inputFailures: number = 0;

  get sessionId(): string {
    return this.activeSessionId;
  }

  /** Whether the kernel currently accepts input for the active session. */
  get inputAllowed(): boolean {
    return this.controlAllowed;
  }

  init(appDir: string, deviceName: string): InitResult {
    const result = new InitResult();
    try {
      const response = JSON.parse(runtimeInit(appDir, deviceName)) as InitResponse;
      result.ok = response !== null && response !== undefined && response.ok !== false;
      result.nativeVersion = nativeVersion();
      result.buildMarker = buildMarker();
    } catch (error) {
      result.ok = false;
      result.message = String(error);
    }
    return result;
  }

  applyServerConfig(idServer: string, relayServer: string, apiServer: string, key: string): ServerConfigResult {
    const payload = new ServerConfigPayload();
    payload.idServer = idServer;
    payload.relayServer = relayServer;
    payload.apiServer = apiServer;
    payload.key = key;
    const result = new ServerConfigResult();
    try {
      const response = JSON.parse(runtimeSetServerConfig(JSON.stringify(payload))) as ServerConfigEnvelope;
      if (response === null || response === undefined) {
        result.message = '内核返回格式异常';
        return result;
      }
      result.ok = response.ok === true;
      result.message = this.serverMessage(response);
      if (response.config !== undefined) {
        this.fillServerResult(result, response.config);
      }
    } catch (error) {
      result.ok = false;
      result.message = String(error);
    }
    return result;
  }

  readServerConfig(): ServerConfigResult {
    const result = new ServerConfigResult();
    try {
      const response = JSON.parse(runtimeGetServerConfig()) as ServerConfigEnvelope;
      if (response === null || response === undefined) {
        return result;
      }
      result.ok = response.ok === true;
      result.message = response.message ?? '';
      this.fillServerResult(result, response.config !== undefined ? response.config : response);
    } catch (error) {
      result.ok = false;
      result.message = String(error);
    }
    return result;
  }

  addSession(target: string, options: SessionStartOptions): ActionResponse {
    this.sequence += 1;
    const requested = 'lingqi-' + Date.now().toString(36) + '-' + this.sequence.toString();
    const response = this.parse((): string => sessionAdd(requested, target, JSON.stringify(options)));
    if (!response.ok) {
      return response;
    }
    const resolved = response.session !== undefined && response.session.sessionId.trim().length > 0
      ? response.session.sessionId.trim() : requested;
    this.activeSessionId = resolved;
    this.controlAllowed = !options.isViewOnly;
    return response;
  }

  startSession(): ActionResponse {
    return this.parse((): string => sessionStart(this.activeSessionId));
  }

  poll(limit: number): ActionResponse {
    return this.parse((): string => sessionPollEvents(this.activeSessionId, limit));
  }

  login(password: string): ActionResponse {
    const payload = JSON.stringify({ password: password, remember: false });
    return this.parse((): string => sessionLogin(this.activeSessionId, payload));
  }

  sendTwoFactor(code: string): ActionResponse {
    return this.parse((): string => sessionSend2fa(this.activeSessionId, code, false));
  }

  closeSession(): void {
    const sessionId = this.activeSessionId;
    this.activeSessionId = '';
    this.controlAllowed = false;
    if (sessionId.length === 0) {
      return;
    }
    try {
      sessionClose(sessionId);
    } catch (error) {
      // closing a session that the kernel already dropped is not an error for the app
    }
  }

  bindSurface(display: number, surfaceId: string): ActionResponse {
    return this.parse((): string => sessionBindSurface(this.activeSessionId, display, surfaceId));
  }

  requestRenderSize(display: number, width: number, height: number): ActionResponse {
    return this.parse((): string => sessionSetSize(this.activeSessionId, display, width, height));
  }

  refresh(display: number): ActionResponse {
    return this.parse((): string => sessionRefresh(this.activeSessionId, display));
  }

  setControlAllowed(allowed: boolean): void {
    this.controlAllowed = allowed;
  }

  parseDisplays(raw: string | undefined): PeerDisplayInfo[] {
    const result: PeerDisplayInfo[] = [];
    if (raw === undefined || raw.length === 0) {
      return result;
    }
    try {
      const parsed = JSON.parse(raw) as PeerDisplayInfo[];
      if (!Array.isArray(parsed)) {
        return result;
      }
      for (let index = 0; index < parsed.length; index++) {
        const item = parsed[index];
        if (item === null || item === undefined) {
          continue;
        }
        const width = Number(item.width);
        const height = Number(item.height);
        if (width > 0 && height > 0) {
          const display: PeerDisplayInfo = { x: Number(item.x), y: Number(item.y), width: width, height: height };
          result.push(display);
        }
      }
    } catch (error) {
      return [];
    }
    return result;
  }

  /** InputSink: one logical event in, one native call out. */
  send(event: LogicalInputEvent): void {
    const sessionId = this.activeSessionId;
    if (sessionId.length === 0 || !this.controlAllowed) {
      return;
    }
    try {
      switch (event.type) {
        case 'keyDown': {
          const key = event as KeyDownEvent;
          this.sendKey(sessionId, key.name, true, false, key.modifiers);
          break;
        }
        case 'keyUp': {
          const key = event as KeyUpEvent;
          this.sendKey(sessionId, key.name, false, false, key.modifiers);
          break;
        }
        case 'keyPress': {
          const key = event as KeyPressEvent;
          this.sendKey(sessionId, key.name, false, true, key.modifiers);
          break;
        }
        case 'pointerMove': {
          const pointer = event as PointerMoveEvent;
          const payload = new MousePayload();
          payload.x = String(pointer.x);
          payload.y = String(pointer.y);
          sessionSendMouse(sessionId, JSON.stringify(payload));
          break;
        }
        case 'pointerDown': {
          const pointer = event as PointerDownEvent;
          const payload = new MousePayload();
          payload.type = 'down';
          payload.buttons = pointer.button;
          sessionSendMouse(sessionId, JSON.stringify(payload));
          break;
        }
        case 'pointerUp': {
          const pointer = event as PointerUpEvent;
          const payload = new MousePayload();
          payload.type = 'up';
          payload.buttons = pointer.button;
          sessionSendMouse(sessionId, JSON.stringify(payload));
          break;
        }
        case 'wheel': {
          const wheel = event as WheelEvent;
          const payload = new MousePayload();
          payload.type = 'wheel';
          payload.x = String(wheel.dx);
          payload.y = String(wheel.dy);
          sessionSendMouse(sessionId, JSON.stringify(payload));
          break;
        }
        case 'text': {
          const text = event as TextEvent;
          sessionInputString(sessionId, text.text);
          break;
        }
      }
    } catch (error) {
      this.inputFailures += 1;
    }
  }

  private sendKey(sessionId: string, name: string, down: boolean, press: boolean, modifiers: Modifiers): void {
    const payload = new KeyPayload(name, down, press, modifiers.alt, modifiers.ctrl, modifiers.shift, modifiers.command);
    sessionInputKey(sessionId, JSON.stringify(payload));
  }

  private fillServerResult(result: ServerConfigResult, source: ServerConfigEnvelope): void {
    result.idServer = source.idServer ?? '';
    result.relayServer = source.relayServer ?? '';
    result.apiServer = source.apiServer ?? '';
    result.key = source.key ?? '';
    result.usingPublicServer = source.usingPublicServer === true;
  }

  /** The kernel's own reason, including the per-field errors it reports when it refuses a config. */
  private serverMessage(response: ServerConfigEnvelope): string {
    const parts: string[] = [];
    const message = (response.message ?? '').trim();
    if (message.length > 0) {
      parts.push(message);
    }
    const errors = response.errors;
    if (errors !== undefined && errors !== null) {
      const idError = (errors.idServer ?? '').trim();
      if (idError.length > 0) {
        parts.push('ID 服务器：' + idError);
      }
      const relayError = (errors.relayServer ?? '').trim();
      if (relayError.length > 0) {
        parts.push('中继服务器：' + relayError);
      }
      const apiError = (errors.apiServer ?? '').trim();
      if (apiError.length > 0) {
        parts.push('API 服务器：' + apiError);
      }
    }
    return parts.join('；');
  }

  private parse(call: () => string): ActionResponse {
    try {
      const parsed = JSON.parse(call()) as ActionResponse;
      if (parsed === null || parsed === undefined || typeof parsed.ok !== 'boolean') {
        const invalid: ActionResponse = { ok: false, action: 'invalid_response', message: '内核返回格式异常' };
        return invalid;
      }
      return parsed;
    } catch (error) {
      const failed: ActionResponse = { ok: false, action: 'exception', message: String(error) };
      return failed;
    }
  }
}
