import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HttpClient, HttpResult } from '../common/HttpClient';

const TAG: string = 'MyCHU';
export const CLASSROOM_RECORDING_BASE: string = 'https://zlb.chd.edu.cn';
export const CLASSROOM_RECORDING_HOME: string = 'https://zlb.chd.edu.cn/jy-mobile-resourcemanage-ui/';
export const CLASSROOM_RECORDING_API: string = 'https://zlb.chd.edu.cn/jy-application-resourcemanage/';
export const CLASSROOM_RECORDING_TOKEN: string =
  'https://zlb.chd.edu.cn/jy-application-resourcemanage/oauth2/token';
export const CLASSROOM_RECORDING_LOGIN: string =
  'https://zlb.chd.edu.cn/jy-application-resourcemanage/oauth2/authorize' +
    '?json=0&returnUri=https%3A%2F%2Fzlb.chd.edu.cn%2Fjy-application-resourcemanage-ui%2F%3Ftype%3Dcas';
export const CLASSROOM_RECORDING_STORAGE_KEY: string = 'jy-mobile-resourcemanage-ui_UserState';
export const CLASSROOM_RECORDING_DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
    'Chrome/147.0.0.0 Safari/537.36';

export interface RecordingTokenResult {
  token: string;
  expiresIn: number;
}

export class ClassroomRecordingAuthError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ClassroomRecordingAuthError';
  }
}

function asString(value: Object | undefined | null): string {
  return typeof value === 'string' ? value : '';
}

function cookieNames(header: string): string {
  const names: string[] = [];
  for (const raw of header.split(';')) {
    const pair = raw.trim();
    const eq = pair.indexOf('=');
    if (eq > 0) {
      names.push(pair.substring(0, eq).trim());
    }
  }
  return names.join(',');
}

/**
 * 课堂实录：对齐原版 CampusServiceEndpoints.classroomRecording。
 * 统一身份根 Cookie 在 WebView 里走 CAS，拿到 zlb.chd.edu.cn 服务 Cookie 后，
 * 用 Cookie 调 oauth2/token 换 jwt_token，再把 token 注入 SPA 的 sessionStorage。
 */
export class ClassroomRecordingService {
  /** 将 WebView 读到的 zlb Cookie 导入原生 HttpClient，并判断是否已具备服务会话。 */
  static importRecordingCookies(cookieHeader: string): boolean {
    if (cookieHeader.length === 0) {
      return false;
    }
    HttpClient.importCookieHeader(CLASSROOM_RECORDING_BASE, cookieHeader);
    HttpClient.saveJar();
    hilog.info(0x0000, TAG, 'record cookies len=%{public}d names=%{public}s',
      cookieHeader.length, cookieNames(cookieHeader));
    return cookieHeader.length > 0;
  }

  /** 把 HttpClient 中 zlb 的 Cookie 播种回 WebView，供 SPA 后续接口使用。 */
  static seedRecordingCookies(): number {
    const header = HttpClient.getCookieHeaderForHost('zlb.chd.edu.cn');
    if (header.length === 0) {
      return 0;
    }
    let count = 0;
    try {
      for (const p of header.split('; ')) {
        if (p.indexOf('=') > 0) {
          webview.WebCookieManager.configCookieSync(CLASSROOM_RECORDING_BASE, p);
          count++;
        }
      }
    } catch (e) {
      hilog.info(0x0000, TAG, 'record seed cookies err %{public}s', JSON.stringify(e));
    }
    return count;
  }

  /** 用服务 Cookie 调 oauth2/token 换取 jwt_token。 */
  static async fetchToken(): Promise<RecordingTokenResult> {
    const headers: Record<string, string> = {
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'User-Agent': CLASSROOM_RECORDING_DESKTOP_UA,
      'Referer': CLASSROOM_RECORDING_HOME,
      'Origin': CLASSROOM_RECORDING_BASE
    };
    const res: HttpResult = await HttpClient.get(CLASSROOM_RECORDING_TOKEN, headers);
    hilog.info(0x0000, TAG, 'record token status=%{public}d len=%{public}d', res.status, res.body.length);
    if (res.status === 401 || res.status === 403) {
      throw new ClassroomRecordingAuthError('课堂实录会话已失效，请重试。');
    }
    if (res.status !== 200) {
      throw new Error(`获取课堂实录令牌失败（HTTP ${res.status}）`);
    }
    let decoded: Object;
    try {
      decoded = JSON.parse(res.body) as Object;
    } catch (e) {
      throw new Error('课堂实录令牌返回格式异常');
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      throw new Error('课堂实录令牌返回格式异常');
    }
    const root = decoded as Record<string, Object>;
    const status = root['status'];
    if (status !== undefined && status !== null && status !== 200 && status !== '200') {
      if (status === 401 || status === '401' || status === 403 || status === '403') {
        throw new ClassroomRecordingAuthError('课堂实录会话已失效，请重试。');
      }
      throw new Error(`课堂实录令牌接口返回错误：${status}`);
    }
    const result = root['result'];
    if (result === null || result === undefined || typeof result !== 'object' || Array.isArray(result)) {
      throw new Error('课堂实录令牌缺少 result');
    }
    const resultObj = result as Record<string, Object>;
    const token = asString(resultObj['jwt_token']);
    if (token.length === 0) {
      throw new Error('课堂实录令牌为空');
    }
    let expiresIn = 0;
    const rawExpires = resultObj['expires_in'];
    if (typeof rawExpires === 'number') {
      expiresIn = rawExpires as number;
    } else if (typeof rawExpires === 'string') {
      expiresIn = Number.parseInt(rawExpires as string, 10);
      if (Number.isNaN(expiresIn)) {
        expiresIn = 0;
      }
    }
    hilog.info(0x0000, TAG, 'record token ok tokenLen=%{public}d expiresIn=%{public}d', token.length, expiresIn);
    return { token: token, expiresIn: expiresIn };
  }

  /** 对齐原版 WebViewSessionStorageTokenSeed：SPA 在 document-start 检查 sessionStorage。 */
  static buildStorageSeedScript(token: string): string {
    const userInfo: Record<string, string> = { 'name': '' };
    const payload: Record<string, Object> = {
      'userInfo': userInfo,
      'showCourseNo': false,
      'token': token
    };
    const payloadJson = JSON.stringify(payload);
    return `(() => {
  if (location.origin !== 'https://zlb.chd.edu.cn' ||
      !location.pathname.startsWith('/jy-mobile-resourcemanage-ui/')) return;
  try {
    sessionStorage.setItem(${JSON.stringify(CLASSROOM_RECORDING_STORAGE_KEY)}, ${JSON.stringify(payloadJson)});
  } catch (e) {}
})();`;
  }
}