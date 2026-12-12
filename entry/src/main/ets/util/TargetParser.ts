/** Classifies what the user typed on the connect tab into a peer id or a direct IP target. */

export type TargetKind = 'id' | 'ip' | 'invalid';

export interface ParsedTarget {
  kind: TargetKind;
  /** Value handed to the native session: digits for an id, host or host:port for a direct target. */
  value: string;
  host: string;
  /** 0 when the user did not type a port. */
  port: number;
  display: string;
  error: string;
}

const ID_MIN_DIGITS = 6;
const ID_MAX_DIGITS = 12;

function invalid(error: string): ParsedTarget {
  return { kind: 'invalid', value: '', host: '', port: 0, display: '', error: error };
}

export function groupDigits(digits: string): string {
  let out = '';
  let count = 0;
  for (let index = digits.length - 1; index >= 0; index--) {
    out = digits.charAt(index) + out;
    count += 1;
    if (count % 3 === 0 && index > 0) {
      out = ' ' + out;
    }
  }
  return out;
}

export function isIpv4(host: string): boolean {
  const parts = host.split('.');
  if (parts.length !== 4) {
    return false;
  }
  for (const part of parts) {
    if (!/^[0-9]{1,3}$/.test(part)) {
      return false;
    }
    if (part.length > 1 && part.charAt(0) === '0') {
      return false;
    }
    const value = Number(part);
    if (value < 0 || value > 255) {
      return false;
    }
  }
  return true;
}

export function parseTarget(raw: string): ParsedTarget {
  const text = (raw ?? '').trim();
  if (text.length === 0) {
    return invalid('请输入设备 ID 或 IP 地址');
  }
  if (/^[0-9\s]+$/.test(text)) {
    const digits = text.replace(/\s+/g, '');
    if (digits.length < ID_MIN_DIGITS || digits.length > ID_MAX_DIGITS) {
      return invalid('设备 ID 应为 6–12 位数字；按地址直连请输入形如 192.0.2.10 或 192.0.2.10:21116');
    }
    return { kind: 'id', value: digits, host: '', port: 0, display: groupDigits(digits), error: '' };
  }
  if (text.charAt(0) === '[' || text.split(':').length > 2) {
    return invalid('暂不支持 IPv6 直连，请使用 IPv4 地址');
  }
  let host = text;
  let port = 0;
  const colon = text.lastIndexOf(':');
  if (colon >= 0) {
    host = text.substring(0, colon);
    const portText = text.substring(colon + 1);
    if (!/^[0-9]{1,5}$/.test(portText)) {
      return invalid('端口应为 1–65535 之间的数字');
    }
    port = Number(portText);
    if (port < 1 || port > 65535) {
      return invalid('端口应为 1–65535 之间的数字');
    }
  }
  if (!isIpv4(host)) {
    if (/^[A-Za-z0-9.-]+$/.test(host)) {
      return invalid('按地址直连只接受 IPv4 地址；域名请先解析为 IP 再连接');
    }
    return invalid('请输入正确的设备 ID 或 IP 地址');
  }
  const value = port > 0 ? host + ':' + port : host;
  return { kind: 'ip', value: value, host: host, port: port, display: value, error: '' };
}
