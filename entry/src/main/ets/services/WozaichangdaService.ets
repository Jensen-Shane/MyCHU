import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { webview } from '@kit.ArkWeb';
import { HttpClient, HttpOptions, HttpResult } from '../common/HttpClient';

const TAG: string = 'MyCHU';
const CAMPUS_BASE: string = 'https://gwwzxy.chd.edu.cn';
const CAMPUS_CAS_LOGIN: string = 'https://gwwzxy.chd.edu.cn/basicinfo/mobile/login/casLogin?openId=&unionId=';
const CAMPUS_HOME_PAGE: string = 'https://gwwzxy.chd.edu.cn/h5/mobile/basicinfo/index/home/homeStudent';
const CAMPUS_HOME_APPS: string = 'https://gwwzxy.chd.edu.cn/basicinfo/mobile/home/getHomeApps?env=0';
const IDS_LOGIN: string = 'https://ids.chd.edu.cn/authserver/login?service=';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/147.0.0.0 Safari/537.36';

export interface CampusAppEntry {
  name: string;
  icon: string;
  page: string;
  path: string;
  id: string;
  appType: string;
}

export interface CampusAppCategory {
  name: string;
  apps: CampusAppEntry[];
}

export class CampusAppAuthError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'CampusAppAuthError';
  }
}

function safeUrl(raw: string): string {
  let u = raw;
  const hash = u.indexOf('#');
  if (hash >= 0) {
    u = u.substring(0, hash);
  }
  const q = u.indexOf('?');
  if (q >= 0) {
    u = u.substring(0, q);
  }
  return u;
}

function cookieValue(header: string, name: string): string {
  for (const raw of header.split(';')) {
    const pair = raw.trim();
    const eq = pair.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    if (pair.substring(0, eq).trim() === name) {
      return pair.substring(eq + 1).trim();
    }
  }
  return '';
}

function asString(value: Object | undefined | null): string {
  return typeof value === 'string' ? value : '';
}

/**
 * 「我在长大」服务：对齐原版 CampusSession.client(campusApp)。
 * 先用统一身份根 Cookie 走 CAS，换取 gwwzxy.chd.edu.cn 的会话（JWSESSION），
 * 再调用 getHomeApps 拉取分类应用列表；打开应用时复用同一套 Cookie。
 */
export class WozaichangdaService {
  static hasCampusCookie(): boolean {
    const header = HttpClient.getCookieHeaderForHost('gwwzxy.chd.edu.cn');
    return cookieValue(header, 'JWSESSION').length > 0;
  }

  static campusCookieValue(name: string): string {
    return cookieValue(HttpClient.getCookieHeaderForHost('gwwzxy.chd.edu.cn'), name);
  }

  /** 统一身份 CAS 入口：带 service 参数，登录成功后会跳到 gwwzxy 的 casLogin 并种下会话。 */
  static buildCasBootstrapUrl(): string {
    return IDS_LOGIN + encodeURIComponent(CAMPUS_CAS_LOGIN);
  }

  /** CAS 落地后把 WebView 里的 gwwzxy Cookie 导入 HttpClient，供原生接口调用。 */
  static importCampusCookies(cookieHeader: string): boolean {
    if (cookieHeader.length === 0) {
      return false;
    }
    HttpClient.importCookieHeader(CAMPUS_BASE, cookieHeader);
    HttpClient.saveJar();
    return cookieValue(cookieHeader, 'JWSESSION').length > 0;
  }

  /**
   * CAS 落地后拉取应用列表：直接使用 WebView 换到的 JWSESSION。
   * 若接口返回未登录，抛出 CampusAppAuthError 由页面重新走一遍 CAS。
   */
  static async fetchAppsWithCookie(jw: string): Promise<CampusAppCategory[]> {
    if (jw.length === 0) {
      throw new CampusAppAuthError('统一身份认证登录已过期，请回到「我的」页重新登录后再试。');
    }
    const res = await WozaichangdaService.postHomeApps(jw);
    hilog.info(0x0000, TAG, 'wozai apps status=%{public}d len=%{public}d', res.status, res.body.length);
    if (WozaichangdaService.looksUnauthorized(res.status, res.body)) {
      throw new CampusAppAuthError('统一身份认证登录已过期，请回到「我的」页重新登录后再试。');
    }
    if (res.status !== 200) {
      throw new Error(`请求失败（HTTP ${res.status}）`);
    }
    return WozaichangdaService.parseApps(res.body);
  }

  /** 兼容旧调用：用已经导入的 gwwzxy 会话直接拉取。 */
  static async fetchApps(): Promise<CampusAppCategory[]> {
    const jw = cookieValue(HttpClient.getCookieHeaderForHost('gwwzxy.chd.edu.cn'), 'JWSESSION');
    return WozaichangdaService.fetchAppsWithCookie(jw);
  }

  private static async postHomeApps(jw: string): Promise<HttpResult> {
    const opts = new HttpOptions();
    opts.method = http.RequestMethod.POST;
    opts.body = '{}';
    opts.headers = {
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'Content-Type': 'application/json;charset=UTF-8',
      'Origin': CAMPUS_BASE,
      'Referer': CAMPUS_HOME_PAGE,
      'User-Agent': DESKTOP_UA,
      'JWSESSION': jw,
      'sec-ch-ua': '"Google Chrome";v="147", "Not.A/Brand";v="8", "Chromium";v="147"',
      'sec-ch-ua-mobile': '?0',
      'sec-ch-ua-platform': '"Windows"'
    };
    return HttpClient.request(CAMPUS_HOME_APPS, opts);
  }

  private static looksUnauthorized(status: number, body: string): boolean {
    if (status === 401 || status === 403) {
      return true;
    }
    return body.indexOf('"code":401') >= 0 || body.indexOf('"code":"401"') >= 0 ||
      body.indexOf('"code":403') >= 0 || body.indexOf('"code":"403"') >= 0 ||
      body.indexOf('"code":103') >= 0 || body.indexOf('"code":"103"') >= 0 ||
      body.indexOf('"msg":"未登录"') >= 0 || body.indexOf('"msg":"登录失效"') >= 0;
  }

  private static parseApps(body: string): CampusAppCategory[] {
    let decoded: Object;
    try {
      decoded = JSON.parse(body) as Object;
    } catch (e) {
      throw new Error('响应不是有效 JSON');
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      throw new Error('响应根节点不是对象');
    }
    const root = decoded as Record<string, Object>;
    const code = root['code'];
    if (code !== 0 && code !== '0') {
      const msg = asString(root['msg']);
      throw new Error(msg.length > 0 ? `API 返回错误：${msg}` : `API 返回错误：${code}`);
    }
    const data = root['data'];
    let rawHome: Object | undefined;
    if (Array.isArray(data)) {
      rawHome = data;
    } else if (data !== undefined && data !== null && typeof data === 'object') {
      rawHome = (data as Record<string, Object>)['home'];
    }
    if (rawHome === undefined || rawHome === null) {
      return [];
    }
    if (!Array.isArray(rawHome)) {
      throw new Error('data.home 不是数组');
    }
    const categories: CampusAppCategory[] = [];
    const rawCategories = rawHome as Object[];
    for (const rawCategory of rawCategories) {
      if (rawCategory === null || typeof rawCategory !== 'object' || Array.isArray(rawCategory)) {
        continue;
      }
      const cat = rawCategory as Record<string, Object>;
      const apps: CampusAppEntry[] = [];
      const rawApps = cat['apps'];
      if (Array.isArray(rawApps)) {
        for (const rawApp of rawApps as Object[]) {
          if (rawApp === null || typeof rawApp !== 'object' || Array.isArray(rawApp)) {
            continue;
          }
          const app = rawApp as Record<string, Object>;
          const entry: CampusAppEntry = {
            name: asString(app['name']),
            icon: asString(app['icon']),
            page: asString(app['page']),
            path: asString(app['path']),
            id: asString(app['id']),
            appType: asString(app['appType'])
          };
          apps.push(entry);
        }
      }
      categories.push({ name: asString(cat['name']), apps: apps });
    }
    return categories;
  }

  /** 对齐原版 resolveAppUri：把 page/path 补全成可打开的地址。 */
  static resolveAppUri(app: CampusAppEntry): string {
    const target = (app.page.length > 0 ? app.page : app.path).trim();
    if (target.length === 0) {
      return '';
    }
    if (target.startsWith('http://') || target.startsWith('https://')) {
      return target;
    }
    if (target.startsWith('//')) {
      return 'https:' + target;
    }
    const routeBase = `${CAMPUS_BASE}/h5/mobile/basicinfo/index`;
    if (target.startsWith('/')) {
      if (target.startsWith('/h5/') || target.startsWith('/basicinfo/')) {
        return CAMPUS_BASE + target;
      }
      return routeBase + target;
    }
    if (target.startsWith('h5/') || target.startsWith('basicinfo/')) {
      return `${CAMPUS_BASE}/${target}`;
    }
    return `${routeBase}/${target}`;
  }

  /** 把 HttpClient 里 gwwzxy 的 Cookie 同步给 WebView，打开应用时直接复用会话。 */
  static seedWebCookies(): number {
    const header = HttpClient.getCookieHeaderForHost('gwwzxy.chd.edu.cn');
    let count = 0;
    try {
      for (const p of header.split('; ')) {
        if (p.indexOf('=') > 0) {
          webviewSeed(p);
          count++;
        }
      }
    } catch (e) {
      hilog.info(0x0000, TAG, 'wozai seed cookie err %{public}s', JSON.stringify(e));
    }
    return count;
  }
}

function webviewSeed(pair: string): void {
  webview.WebCookieManager.configCookieSync(CAMPUS_BASE, pair);
}