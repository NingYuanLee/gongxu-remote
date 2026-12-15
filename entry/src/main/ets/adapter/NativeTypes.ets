/** Shapes returned by the RustDesk native HAR. Only the fields this app reads are declared. */

export interface SessionSnapshot {
  sessionId: string;
  coreSessionId?: string;
  phase: string;
  lastError?: string;
}

export interface NativeEvent {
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
  /** Cursor events: cursor_position uses x/y, cursor_data adds a bitmap and its hotspot. */
  id?: string;
  x?: string;
  y?: string;
  width?: string;
  height?: string;
  hotx?: string;
  hoty?: string;
  colors?: string;
}

export interface ActionResponse {
  ok: boolean;
  action: string;
  message?: string;
  session?: SessionSnapshot;
  events?: NativeEvent[];
}

export interface PeerDisplayInfo {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface SessionStartOptions {
  password: string;
  connToken?: string;
  forceRelay: boolean;
  isFileTransfer: boolean;
  isViewCamera: boolean;
  isViewOnly: boolean;
  isTerminal?: boolean;
  passwordEphemeral?: boolean;
}

/** Per-field reasons the kernel reports when it refuses a server configuration. */
export interface ServerFieldErrors {
  idServer?: string;
  relayServer?: string;
  apiServer?: string;
}

/** Server configuration as the kernel reports it; also used for the response envelope. */
export interface ServerConfigEnvelope {
  ok?: boolean;
  message?: string;
  errors?: ServerFieldErrors;
  config?: ServerConfigEnvelope;
  mode?: string;
  idServer?: string;
  relayServer?: string;
  apiServer?: string;
  key?: string;
  effectiveApiServer?: string;
  usingPublicServer?: boolean;
  remoteReachable?: boolean;
  accountAvailable?: boolean;
}

export interface InitResponse {
  ok?: boolean;
  message?: string;
}
