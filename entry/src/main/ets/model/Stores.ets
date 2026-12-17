/** Local persistence for the server settings and the saved device list. */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { DeviceRecord, ServerConfigData } from './Models';

const STORE_NAME = 'lingqi_remote';
const KEY_SERVER = 'server_config';
const KEY_DEVICES = 'saved_devices';
const KEY_PRIVACY_MODE = 'privacy_mode';
const KEY_LOCK_ON_DISCONNECT = 'lock_on_disconnect';

export class LocalStore {
  private store: preferences.Preferences | undefined = undefined;

  open(context: common.Context): boolean {
    try {
      this.store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      return true;
    } catch (error) {
      this.store = undefined;
      return false;
    }
  }

  hasConsent(revision: string): boolean {
    return this.readString('privacy_consent_revision') === revision;
  }

  acceptPolicy(revision: string): boolean {
    return this.writeString('privacy_consent_revision', revision);
  }

  loadServer(): ServerConfigData {
    const result = new ServerConfigData();
    const raw = this.readString(KEY_SERVER);
    if (raw.length === 0) {
      return result;
    }
    try {
      const parsed = JSON.parse(raw) as ServerConfigData;
      result.idServer = parsed.idServer ?? '';
      result.relayServer = parsed.relayServer ?? '';
      result.apiServer = parsed.apiServer ?? '';
      result.key = parsed.key ?? '';
    } catch (error) {
      return new ServerConfigData();
    }
    return result;
  }

  saveServer(config: ServerConfigData): boolean {
    return this.writeString(KEY_SERVER, JSON.stringify(config));
  }

  loadDevices(): DeviceRecord[] {
    const result: DeviceRecord[] = [];
    const raw = this.readString(KEY_DEVICES);
    if (raw.length === 0) {
      return result;
    }
    try {
      const parsed = JSON.parse(raw) as DeviceRecord[];
      if (!Array.isArray(parsed)) {
        return result;
      }
      for (let index = 0; index < parsed.length; index++) {
        const item = parsed[index];
        if (item === null || item === undefined) {
          continue;
        }
        if (typeof item.id !== 'string' || typeof item.value !== 'string' || typeof item.kind !== 'string') {
          continue;
        }
        const record = new DeviceRecord();
        record.id = item.id;
        record.alias = typeof item.alias === 'string' ? item.alias : '';
        record.kind = item.kind;
        record.value = item.value;
        record.display = typeof item.display === 'string' ? item.display : item.value;
        record.serverIdentity = typeof item.serverIdentity === 'string' ? item.serverIdentity : '';
        record.savedAt = typeof item.savedAt === 'number' ? item.savedAt : 0;
        result.push(record);
      }
    } catch (error) {
      return [];
    }
    return result;
  }

  saveDevices(devices: DeviceRecord[]): boolean {
    return this.writeString(KEY_DEVICES, JSON.stringify(devices));
  }

  loadPrivacyMode(): boolean {
    const raw = this.readString(KEY_PRIVACY_MODE);
    return raw.length === 0 ? true : raw === '1';
  }

  savePrivacyMode(on: boolean): boolean {
    return this.writeString(KEY_PRIVACY_MODE, on ? '1' : '0');
  }

  loadLockOnDisconnect(): boolean {
    const raw = this.readString(KEY_LOCK_ON_DISCONNECT);
    return raw.length === 0 ? true : raw === '1';
  }

  saveLockOnDisconnect(on: boolean): boolean {
    return this.writeString(KEY_LOCK_ON_DISCONNECT, on ? '1' : '0');
  }

  private readString(key: string): string {
    if (this.store === undefined) {
      return '';
    }
    try {
      return this.store.getSync(key, '') as string;
    } catch (error) {
      return '';
    }
  }

  private writeString(key: string, value: string): boolean {
    if (this.store === undefined) {
      return false;
    }
    try {
      this.store.putSync(key, value);
      this.store.flushSync();
      return true;
    } catch (error) {
      return false;
    }
  }
}
