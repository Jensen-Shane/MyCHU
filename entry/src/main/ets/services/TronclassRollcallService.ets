import { http } from '@kit.NetworkKit';
import { url } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HttpClient, HttpOptions, HttpResult } from '../common/HttpClient';

const TAG: string = 'MyCHU';
const BASE: string = 'https://course-online.chd.edu.cn';
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 6.0; Nexus 5 Build/MRA58N) AppleWebKit/537.36 (KHTML, like Gecko) ' +
    'Chrome/141.0.0.0 Mobile Safari/537.36 TronClass/Common';

export enum RollcallType {
  Number = 'number',
  Qr = 'qr',
  Radar = 'radar',
  Unknown = 'unknown'
}

export enum RollcallFailure {
  Network = 'network',
  Authentication = 'authentication',
  InvalidResponse = 'invalid_response',
  Rejected = 'rejected',
  Ended = 'ended',
  Uncertain = 'uncertain'
}

export interface TronclassRollcall {
  id: string;
  courseId: string;
  courseTitle: string;
  type: RollcallType;
}

export class RollcallException extends Error {
  failure: RollcallFailure;

  constructor(failure: RollcallFailure, message?: string) {
    super(message !== undefined && message.length > 0 ? message : RollcallException.messageOf(failure));
    this.name = 'RollcallException';
    this.failure = failure;
  }

  static messageOf(failure: RollcallFailure): string {
    switch (failure) {
      case RollcallFailure.Network:
        return '签到暂时无法更新，请稍后重试。';
      case RollcallFailure.Authentication:
        return '畅课登录已失效，请重新登录后再操作。';
      case RollcallFailure.InvalidResponse:
        return '畅课返回异常，请刷新后重试。';
      case RollcallFailure.Rejected:
        return '应答未成功，请核对签到码或重新扫码。';
      case RollcallFailure.Ended:
        return '本次点名已结束。';
      case RollcallFailure.Uncertain:
        return '应答结果待确认，请刷新签到状态后查看。';
      default:
        return '签到操作失败，请重试。';
    }
  }
}

export interface RollcallQrResult {
  ok: boolean;
  data: Object;
  message: string;
}

export function rollcallTypeLabel(type: RollcallType): string {
  switch (type) {
    case RollcallType.Number:
      return '数字点名';
    case RollcallType.Qr:
      return '扫码点名';
    case RollcallType.Radar:
      return '雷达点名';
    default:
      return '畅课点名';
  }
}

/** 只接受正整数字符串或数字，返回规范化的十进制字符串；无效返回空串。 */
export function rollcallIdentifier(value: Object | undefined | null): string {
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value !== 'string' && typeof value !== 'number') {
    return '';
  }
  const text = typeof value === 'string' ? (value as string).trim() : (value as number).toString();
  if (!/^[0-9]+$/.test(text)) {
    return '';
  }
  try {
    const n = Number.parseInt(text, 10);
    if (!Number.isFinite(n) || n <= 0) {
      return '';
    }
    return n.toString();
  } catch (e) {
    return '';
  }
}

function rollcallTypeOf(source: Object | undefined | null): RollcallType {
  if (source === 'number') {
    return RollcallType.Number;
  }
  if (source === 'qr') {
    return RollcallType.Qr;
  }
  if (source === 'radar') {
    return RollcallType.Radar;
  }
  return RollcallType.Unknown;
}

/** 对齐原版 TronclassRollcall.parseList：只保留进行中、未过期、本人未签到的点名。 */
export function parseRollcallList(root: Object): TronclassRollcall[] {
  if (root === null || typeof root !== 'object' || Array.isArray(root)) {
    throw new RollcallException(RollcallFailure.InvalidResponse);
  }
  const obj = root as Record<string, Object>;
  const rawList = obj['rollcalls'];
  if (rawList === undefined || rawList === null || !Array.isArray(rawList)) {
    throw new RollcallException(RollcallFailure.InvalidResponse);
  }
  const list = rawList as Object[];
  const seen: Map<string, TronclassRollcall> = new Map<string, TronclassRollcall>();
  for (const raw of list) {
    if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
      throw new RollcallException(RollcallFailure.InvalidResponse);
    }
    const item = raw as Record<string, Object>;
    if (item['rollcall_status'] !== 'in_progress' || item['is_expired'] !== false ||
      item['status'] !== 'absent') {
      continue;
    }
    const id = rollcallIdentifier(item['rollcall_id']);
    const courseId = rollcallIdentifier(item['course_id']);
    if (id.length === 0 || courseId.length === 0) {
      throw new RollcallException(RollcallFailure.InvalidResponse);
    }
    if (seen.has(id)) {
      continue;
    }
    const rawTitle = item['course_title'];
    const courseTitle = typeof rawTitle === 'string' ? (rawTitle as string).trim() : '';
    const record: TronclassRollcall = {
      id: id,
      courseId: courseId,
      courseTitle: courseTitle,
      type: rollcallTypeOf(item['source'])
    };
    seen.set(id, record);
  }
  const result: TronclassRollcall[] = [];
  seen.forEach((value: TronclassRollcall) => {
    result.push(value);
  });
  return result;
}

export class TronclassRollcallService {
  private static apiHeaders(): Record<string, string> {
    return {
      'Accept': 'application/json',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'X-Requested-With': 'XMLHttpRequest',
      'User-Agent': MOBILE_UA
    };
  }

  private static async request(method: http.RequestMethod, path: string,
    body: Object | null): Promise<HttpResult> {
    const opts = new HttpOptions();
    opts.method = method;
    opts.headers = TronclassRollcallService.apiHeaders();
    if (body !== null) {
      opts.headers['Content-Type'] = 'application/json';
      opts.body = JSON.stringify(body);
    }
    return HttpClient.request(BASE + path, opts);
  }

  static async fetchActive(): Promise<TronclassRollcall[]> {
    let res: HttpResult;
    try {
      res = await TronclassRollcallService.request(http.RequestMethod.GET, '/api/radar/rollcalls', null);
    } catch (e) {
      hilog.info(0x0000, TAG, 'rollcall fetch err %{public}s', JSON.stringify(e));
      throw new RollcallException(RollcallFailure.Network);
    }
    const decoded = TronclassRollcallService.decode(res, false);
    if (decoded === null) {
      throw new RollcallException(RollcallFailure.InvalidResponse);
    }
    return parseRollcallList(decoded);
  }

  static async answerNumber(item: TronclassRollcall, code: string): Promise<void> {
    if (item.type !== RollcallType.Number || !/^[0-9]{4}$/.test(code)) {
      throw new RollcallException(RollcallFailure.Rejected);
    }
    const body: Record<string, Object> = {
      'deviceId': TronclassRollcallService.uuid(),
      'numberCode': code
    };
    await TronclassRollcallService.answer(item.id, 'answer_number_rollcall', body);
  }

  static async answerQr(item: TronclassRollcall, data: Object): Promise<void> {
    if (item.type !== RollcallType.Qr) {
      throw new RollcallException(RollcallFailure.Rejected);
    }
    const body: Record<string, Object> = {
      'data': data,
      'deviceId': TronclassRollcallService.uuid()
    };
    await TronclassRollcallService.answer(item.id, 'answer_qr_rollcall', body);
  }

  private static async answer(id: string, action: string, body: Record<string, Object>): Promise<void> {
    if (rollcallIdentifier(id).length === 0) {
      throw new RollcallException(RollcallFailure.Rejected);
    }
    let res: HttpResult;
    try {
      res = await TronclassRollcallService.request(http.RequestMethod.PUT,
        `/api/rollcall/${id}/${action}`, body);
    } catch (e) {
      hilog.info(0x0000, TAG, 'rollcall answer err %{public}s', JSON.stringify(e));
      throw new RollcallException(RollcallFailure.Uncertain);
    }
    const decoded = TronclassRollcallService.decode(res, true);
    if (decoded !== null) {
      const obj = decoded as Record<string, Object>;
      const success = obj['success'];
      const ok = obj['ok'];
      const status = obj['status'];
      const error = obj['error'];
      const hasError = error !== undefined && error !== null && error !== false && error !== '';
      let statusFailed = false;
      if (typeof status === 'string') {
        statusFailed = /error|fail|invalid|wrong|denied/i.test(status as string);
      }
      if (success === false || ok === false || status === false || hasError || statusFailed) {
        throw new RollcallException(RollcallFailure.Rejected);
      }
    }
  }

  private static decode(res: HttpResult, answer: boolean): Object | null {
    const text = res.body.trim();
    if (res.status === 401 || res.status === 403 ||
      (res.status >= 300 && res.status < 400) || text.startsWith('<')) {
      throw new RollcallException(RollcallFailure.Authentication);
    }
    if (res.status === 410) {
      throw new RollcallException(RollcallFailure.Ended);
    }
    let decoded: Object | null = null;
    if (text.length > 0) {
      try {
        decoded = JSON.parse(text) as Object;
      } catch (e) {
        if (res.status === 200) {
          throw new RollcallException(RollcallFailure.InvalidResponse);
        }
      }
    }
    if (answer && decoded !== null && typeof decoded === 'object' && !Array.isArray(decoded)) {
      const obj = decoded as Record<string, Object>;
      const rawState = obj['rollcall_status'] !== undefined ? obj['rollcall_status'] : obj['status'];
      const state = typeof rawState === 'string' ? (rawState as string) : '';
      const rawError = obj['error'];
      const error = typeof rawError === 'string' ? (rawError as string) : '';
      const endedStates: string[] = ['ended', 'expired', 'closed', 'finished'];
      const endedErrors: string[] = ['rollcall_ended', 'rollcall_expired'];
      if (endedStates.indexOf(state) >= 0 || endedErrors.indexOf(error) >= 0 || obj['is_expired'] === true) {
        throw new RollcallException(RollcallFailure.Ended);
      }
    }
    if (res.status !== 200) {
      if (answer) {
        throw new RollcallException(res.status >= 500 ? RollcallFailure.Uncertain : RollcallFailure.Rejected);
      }
      throw new RollcallException(RollcallFailure.Network);
    }
    if (answer && text.length === 0) {
      return null;
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      throw new RollcallException(answer ? RollcallFailure.Uncertain : RollcallFailure.InvalidResponse);
    }
    return decoded;
  }

  private static uuid(): string {
    try {
      const random = cryptoFramework.createRandom();
      const blob = random.generateRandomSync(16);
      const bytes = blob.data as Uint8Array;
      if (bytes.length >= 16) {
        bytes[6] = (bytes[6] & 0x0f) | 0x40;
        bytes[8] = (bytes[8] & 0x3f) | 0x80;
        const hex: string[] = [];
        for (let i = 0; i < 16; i++) {
          let part = bytes[i].toString(16);
          while (part.length < 2) {
            part = '0' + part;
          }
          hex.push(part);
        }
        const all = hex.join('');
        return `${all.substring(0, 8)}-${all.substring(8, 12)}-${all.substring(12, 16)}-${all.substring(16, 20)}-${all.substring(20)}`;
      }
    } catch (e) {
      hilog.info(0x0000, TAG, 'rollcall uuid random err %{public}s', JSON.stringify(e));
    }
    // 仅作降级兜底：标准 v4 格式仍可被服务端接受。
    let fallback = '';
    const chars = '0123456789abcdef';
    for (let i = 0; i < 32; i++) {
      fallback += chars.charAt(Math.floor(Math.random() * 16));
    }
    return `${fallback.substring(0, 8)}-${fallback.substring(8, 12)}-4${fallback.substring(13, 16)}-` +
      `a${fallback.substring(17, 20)}-${fallback.substring(20)}`;
  }
}

export function decodeRollcallQr(rawValue: string, rollcall: TronclassRollcall): RollcallQrResult {
  try {
    const raw = rawValue.trim();
    let decoded: Object | null = null;
    if (raw.startsWith('{')) {
      decoded = JSON.parse(raw) as Object;
    } else {
      let uri: url.URL;
      try {
        uri = new url.URL(raw, BASE);
      } catch (e) {
        return { ok: false, data: '', message: '二维码无法识别，请重新扫描。' };
      }
      const rawTrim = raw;
      const baseUrl = new url.URL(BASE);
      const hostOk = uri.hostname === baseUrl.hostname;
      const portOk = uri.port.length === 0 || uri.port === '443' || uri.port === baseUrl.port;
      const schemeOk = uri.protocol === 'https:';
      if (uri.hash.length > 0 || uri.username.length > 0 || uri.password.length > 0 ||
        !schemeOk || !hostOk || !portOk || rawTrim.length === 0 ||
        (uri.pathname !== '/j' && uri.pathname !== '/scanner-jumper')) {
        return { ok: false, data: '', message: '请扫描当前课程的签到二维码。' };
      }
      const plain = uri.searchParams.get('_p');
      if (plain !== null) {
        try {
          decoded = JSON.parse(plain) as Object;
        } catch (e) {
          decoded = null;
        }
      }
      if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded) ||
        Object.keys(decoded as Record<string, Object>).length === 0) {
        const packed = uri.searchParams.get('p');
        decoded = parsePackedRollcallQr(packed !== null ? packed : '');
      }
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      return { ok: false, data: '', message: '二维码不是有效的签到码，请重新扫描。' };
    }
    const obj = decoded as Record<string, Object>;
    const data = obj['data'];
    if (data === undefined || data === null || (typeof data === 'string' && (data as string).length === 0)) {
      return { ok: false, data: '', message: '二维码不是有效的签到码，请重新扫描。' };
    }
    if (Object.keys(obj).indexOf('rollcallId') >= 0) {
      const id = rollcallIdentifier(obj['rollcallId']);
      if (id !== rollcall.id) {
        return { ok: false, data: '', message: '二维码与当前点名不匹配，请重新扫描。' };
      }
    }
    if (Object.keys(obj).indexOf('courseId') >= 0) {
      const courseId = rollcallIdentifier(obj['courseId']);
      if (courseId !== rollcall.courseId) {
        return { ok: false, data: '', message: '二维码与当前点名不匹配，请重新扫描。' };
      }
    }
    return { ok: true, data: data as Object, message: '' };
  } catch (e) {
    return { ok: false, data: '', message: '二维码无法识别，请重新扫描。' };
  }
}

/** 对齐原版 parsePackedRollcallQr（CHURollcallTool 的字典/转义压缩格式）。 */
export function parsePackedRollcallQr(text: string): Record<string, Object> {
  const keys: string[] = [
    'courseId',
    'activityId',
    'activityType',
    'data',
    'rollcallId',
    'groupSetId',
    'accessCode',
    'action',
    'enableGroupRollcall',
    'createUser',
    'joinCourse'
  ];
  const result: Record<string, Object> = {};
  const segments = text.split('!');
  for (const segment of segments) {
    if (segment.length === 0) {
      continue;
    }
    const separator = segment.indexOf('~');
    if (separator < 0) {
      throw new Error('Invalid QR segment');
    }
    const rawKey = segment.substring(0, separator);
    const value = segment.substring(separator + 1);
    const packed = Number.parseInt(rawKey, 36);
    const name = Number.isFinite(packed) && packed >= 0 && packed < keys.length ? keys[packed] : rawKey;
    if (Object.keys(result).indexOf(name) >= 0) {
      throw new Error('Duplicate QR key');
    }
    if (value.startsWith('\u001a')) {
      if (value === '\u001a1') {
        result[name] = true;
      } else if (value === '\u001a0') {
        result[name] = false;
      } else if (value === '\u001a2') {
        result[name] = 'classroom-exam';
      } else if (value === '\u001a3') {
        result[name] = 'feedback';
      } else if (value === '\u001a4') {
        result[name] = 'vote';
      } else {
        result[name] = value;
      }
    } else if (value.startsWith('\u0010')) {
      const rawParts = value.substring(1).split('.');
      const numbers: number[] = [];
      for (const part of rawParts) {
        const n = Number.parseInt(part, 36);
        if (!Number.isFinite(n)) {
          throw new Error('Invalid QR number');
        }
        numbers.push(n);
      }
      if (numbers.length > 2) {
        throw new Error('Invalid QR number');
      }
      result[name] = numbers.length === 1 ? numbers[0] : Number.parseFloat(`${numbers[0]}.${numbers[1]}`);
    } else {
      result[name] = value.split('\u001f').join('~').split('\u001e').join('!');
    }
  }
  return result;
}