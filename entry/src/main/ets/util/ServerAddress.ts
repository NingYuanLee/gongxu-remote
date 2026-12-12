/** Validation for the three server fields on the settings tab. */

export interface AddressCheck {
  ok: boolean;
  host: string;
  port: number;
  normalized: string;
  error: string;
}

export interface KeyCheck {
  ok: boolean;
  value: string;
  error: string;
  warning: string;
}

export const DEFAULT_ID_PORT = 21116;
export const DEFAULT_RELAY_PORT = 21117;

function isHostname(host: string): boolean {
  if (host.length === 0 || host.length > 253) {
    return false;
  }
  return /^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$/.test(host);
}

function stripScheme(text: string): string {
  let value = text;
  const lower = value.toLowerCase();
  if (lower.startsWith('http://')) {
    value = value.substring(7);
  } else if (lower.startsWith('https://')) {
    value = value.substring(8);
  }
  const slash = value.indexOf('/');
  if (slash >= 0) {
    value = value.substring(0, slash);
  }
  return value;
}

export function checkServerAddress(raw: string, defaultPort: number, required: boolean, label: string): AddressCheck {
  const text = stripScheme((raw ?? '').trim());
  if (text.length === 0) {
    if (required) {
      return { ok: false, host: '', port: 0, normalized: '', error: '请填写' + label };
    }
    return { ok: true, host: '', port: 0, normalized: '', error: '' };
  }
  if (text.split(':').length > 2) {
    return { ok: false, host: '', port: 0, normalized: '', error: label + '暂不支持 IPv6 地址' };
  }
  let host = text;
  let port = defaultPort;
  const colon = text.lastIndexOf(':');
  if (colon >= 0) {
    host = text.substring(0, colon);
    const portText = text.substring(colon + 1);
    if (!/^[0-9]{1,5}$/.test(portText)) {
      return { ok: false, host: '', port: 0, normalized: '', error: label + '的端口应为 1–65535 之间的数字' };
    }
    port = Number(portText);
    if (port < 1 || port > 65535) {
      return { ok: false, host: '', port: 0, normalized: '', error: label + '的端口应为 1–65535 之间的数字' };
    }
  }
  const looksNumeric = /^[0-9.]+$/.test(host);
  if (looksNumeric) {
    const parts = host.split('.');
    const valid = parts.length === 4 && parts.every((part: string) => {
      if (!/^[0-9]{1,3}$/.test(part)) {
        return false;
      }
      const value = Number(part);
      return value >= 0 && value <= 255;
    });
    if (!valid) {
      return { ok: false, host: '', port: 0, normalized: '', error: label + '的地址不正确' };
    }
  } else if (!isHostname(host)) {
    return { ok: false, host: '', port: 0, normalized: '', error: label + '的地址不正确' };
  }
  return { ok: true, host: host, port: port, normalized: host + ':' + port, error: '' };
}

export function checkApiServer(raw: string): AddressCheck {
  const text = (raw ?? '').trim();
  if (text.length === 0) {
    return { ok: true, host: '', port: 0, normalized: '', error: '' };
  }
  const check = checkServerAddress(text, 21114, true, 'API 服务器');
  if (!check.ok) {
    return check;
  }
  const scheme = /^https:\/\//i.test(text) ? 'https://' : 'http://';
  return { ok: true, host: check.host, port: check.port, normalized: scheme + check.normalized, error: '' };
}

export function checkServerKey(raw: string): KeyCheck {
  const value = (raw ?? '').trim();
  if (value.length === 0) {
    return { ok: false, value: '', error: '请填写服务器公钥', warning: '' };
  }
  if (/\s/.test(value)) {
    return { ok: false, value: value, error: '公钥中不能包含空格或换行', warning: '' };
  }
  if (!/^[A-Za-z0-9+/=_-]+$/.test(value)) {
    return { ok: false, value: value, error: '公钥应为 Base64 字符', warning: '' };
  }
  return { ok: true, value: value, error: '', warning: value.length < 40 ? '公钥长度偏短，请确认是否粘贴完整' : '' };
}

/** Non-reversible fingerprint used to tell one server identity from another in saved devices. */
export function fnv1aHex(text: string): string {
  let hash = 0x811c9dc5;
  for (let index = 0; index < text.length; index++) {
    hash ^= text.charCodeAt(index);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return hash.toString(16).padStart(8, '0');
}

export function serverIdentity(idServer: string, key: string): string {
  return idServer.trim().toLowerCase() + '#' + fnv1aHex(key.trim());
}
