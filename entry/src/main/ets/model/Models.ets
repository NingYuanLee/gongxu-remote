/** Plain data kept in memory and in local preferences. No password is ever stored. */

export class ServerConfigData {
  idServer: string = '';
  relayServer: string = '';
  apiServer: string = '';
  key: string = '';
}

export class DeviceRecord {
  id: string = '';
  alias: string = '';
  /** 'id' or 'ip'. */
  kind: string = 'id';
  /** Native target string: digits for an id, host or host:port for a direct target. */
  value: string = '';
  display: string = '';
  /** Server identity the id was saved under; empty for direct targets. */
  serverIdentity: string = '';
  savedAt: number = 0;
}

export class SessionInfo {
  hostname: string = '';
  platform: string = '';
  version: string = '';
  secure: boolean = false;
  direct: boolean = false;
  streamType: string = '';
  display: number = 0;
  remoteWidth: number = 0;
  remoteHeight: number = 0;
  remoteSizeKnown: boolean = false;
}
