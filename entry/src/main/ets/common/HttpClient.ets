import { http } from '@kit.NetworkKit';
import { url } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { webview } from '@kit.ArkWeb';
import { Prefs } from './Prefs';

const KEY_COOKIE_JAR: string = 'cookie_jar';

export interface HttpResult {
  status: number;
  body: string;
  location: string;
}

export class HttpOptions {
  method: http.RequestMethod = http.RequestMethod.GET;
  headers: Record<string, string> = {};
  body: string = '';
  /** 传入独立 CookieJar 时，本次请求（含重定向链）只读写该 Jar，不触碰全局会话。 */
  jar: CookieJar | null = null;
  maxHops: number = 8;
  connectTimeout: number = 15000;
  readTimeout: number = 20000;
}

const DEFAULT_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0.6778.200 Mobile Safari/537.36';

/**
 * 按主机名保存 Cookie 的独立容器。
 * 既作为 HttpClient 的全局会话，也用于静默重登的隔离会话：
 * 先在独立 Jar 里跑完整条 CAS 登录链，探针确认成功后再一次性提交到全局 Jar，
 * 失败不会污染当前还能用的会话。
 */
export class CookieJar {
  private cookiesByHost: Map<string, Map<string, string>> = new Map<string, Map<string, string>>();

  private isValidCookieName(name: string): boolean {
    if (name.length === 0) {
      return false;
    }
    const extra: string = "!#$%&'*+-.^_`|~";
    for (let i = 0; i < name.length; i++) {
      const c = name.charCodeAt(i);
      const alnum = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
      if (!alnum && extra.indexOf(name.charAt(i)) < 0) {
        return false;
      }
    }
    return true;
  }

  cookieHeaderForHost(host: string): string {
    const cookies = this.cookiesByHost.get(host);
    if (cookies === undefined || cookies.size === 0) {
      return '';
    }
    const parts: string[] = [];
    cookies.forEach((value: string, name: string) => {
      if (this.isValidCookieName(name)) {
        parts.push(`${name}=${value}`);
      }
    });
    return parts.join('; ');
  }

  cookieHeaderForUrl(urlString: string): string {
    return this.cookieHeaderForHost(HttpClient.hostOf(urlString));
  }

  absorbCookies(urlString: string, setCookie: string): void {
    if (setCookie.length === 0) {
      return;
    }
    const host = HttpClient.hostOf(urlString);
    if (host.length === 0) {
      return;
    }
    let cookies = this.cookiesByHost.get(host);
    if (cookies === undefined) {
      cookies = new Map<string, string>();
      this.cookiesByHost.set(host, cookies);
    }
    // HarmonyOS 的 HttpResponse.cookies 来自 libcurl 的 CURLINFO_COOKIELIST：
    // 每行是一条制表符分隔的 Netscape Cookie（HttpOnly 行以 "#HttpOnly_" 开头），
    // 可能包含 Path/Expires/Domain 等属性，不能按普通 "a=1; b=2" 头解析。
    // 这里同时兼容 Netscape 行与标准 Set-Cookie 字符串。
    const lines: string[] = setCookie.split(/\r?\n/);
    for (const rawLine of lines) {
      const line = rawLine.trim();
      if (line.length === 0) {
        continue;
      }
      let name = '';
      let value = '';
      if (line.indexOf('\t') >= 0) {
        let clean = line;
        if (clean.startsWith('#HttpOnly_')) {
          clean = clean.substring('#HttpOnly_'.length);
        } else if (clean.startsWith('#')) {
          continue;
        }
        const fields: string[] = clean.split('\t');
        if (fields.length < 7) {
          continue;
        }
        const expires = Number(fields[4].trim());
        name = fields[5].trim();
        value = fields.slice(6).join('\t').trim();
        if (!Number.isNaN(expires) && expires > 0 && expires * 1000 <= Date.now()) {
          if (cookies.has(name)) {
            cookies.delete(name);
          }
          continue;
        }
      } else {
        if (line.startsWith('#')) {
          continue;
        }
        const parts: string[] = line.split(';');
        const pair = parts[0].trim();
        const eq = pair.indexOf('=');
        if (eq <= 0) {
          continue;
        }
        name = pair.substring(0, eq).trim();
        value = pair.substring(eq + 1).trim();
        for (let i = 1; i < parts.length; i++) {
          const attr = parts[i].trim();
          const attrEq = attr.indexOf('=');
          const attrName = (attrEq >= 0 ? attr.substring(0, attrEq) : attr).trim().toLowerCase();
          const attrValue = attrEq >= 0 ? attr.substring(attrEq + 1).trim() : '';
          if (attrName === 'max-age') {
            const seconds = Number(attrValue);
            if (!Number.isNaN(seconds) && seconds <= 0) {
              value = '';
            }
          } else if (attrName === 'expires') {
            const at = Date.parse(attrValue);
            if (!Number.isNaN(at) && at <= Date.now()) {
              value = '';
            }
          }
        }
      }
      if (!this.isValidCookieName(name)) {
        continue;
      }
      if (value.length === 0) {
        if (cookies.has(name)) {
          cookies.delete(name);
        }
        continue;
      }
      cookies.set(name, value);
    }
    if (cookies.size === 0) {
      this.cookiesByHost.delete(host);
    }
  }

  /** 导入形如 "a=1; b=2" 的 Cookie 头（来自 ArkWeb 的 WebCookieManager 或已保存会话）。 */
  importCookieHeader(urlString: string, header: string): void {
    if (header.length === 0) {
      return;
    }
    const host = HttpClient.hostOf(urlString);
    const cookies = new Map<string, string>();
    for (const raw of header.split(';')) {
      const pair = raw.trim();
      const eq = pair.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name = pair.substring(0, eq).trim();
      const value = pair.substring(eq + 1).trim();
      if (this.isValidCookieName(name) && value.length > 0) {
        cookies.set(name, value);
      }
    }
    if (cookies.size > 0) {
      this.cookiesByHost.set(host, cookies);
    }
  }

  clear(): void {
    this.cookiesByHost.clear();
  }

  clearHost(host: string): void {
    this.cookiesByHost.delete(host);
  }

  hostNames(): string[] {
    const names: string[] = [];
    this.cookiesByHost.forEach((_cookies: Map<string, string>, host: string) => {
      names.push(host);
    });
    return names;
  }

  /** 用另一个 Jar 的某个主机 Cookie 完整替换当前 Jar 中该主机（不存在则清空）。 */
  replaceHostFrom(host: string, source: CookieJar): void {
    const src = source.cookiesByHost.get(host);
    if (src === undefined || src.size === 0) {
      this.cookiesByHost.delete(host);
      return;
    }
    const copy = new Map<string, string>();
    src.forEach((value: string, name: string) => {
      copy.set(name, value);
    });
    this.cookiesByHost.set(host, copy);
  }

  snapshotForStorage(): Record<string, Record<string, string>> {
    const obj: Record<string, Record<string, string>> = {};
    this.cookiesByHost.forEach((cookies: Map<string, string>, host: string) => {
      const entry: Record<string, string> = {};
      cookies.forEach((value: string, name: string) => {
        entry[name] = value;
      });
      obj[host] = entry;
    });
    return obj;
  }

  restoreFromStorage(obj: Record<string, Record<string, string>>): void {
    for (const host of Object.keys(obj)) {
      const cookies = new Map<string, string>();
      const entry = obj[host];
      for (const name of Object.keys(entry)) {
        if (this.isValidCookieName(name)) {
          cookies.set(name, entry[name]);
        }
      }
      if (cookies.size > 0) {
        this.cookiesByHost.set(host, cookies);
      }
    }
  }
}

/**
 * 带 Cookie Jar 的 HTTP 客户端。
 * 校园门户/教务/统一身份认证都是基于会话 Cookie 的多跳登录，这里按主机名维护 Cookie。
 * 注意：鸿蒙 http.request 默认由系统自动跟随 3xx（实测 maxRedirects:0 会直接抛出重定向次数超限），
 * 最终响应里的 res.cookies 来自整条重定向链，这里逐次吸收并持久化；若系统返回 3xx 则再走手动跟随兜底。
 */
export class HttpClient {
  private static jar: CookieJar = new CookieJar();

  static hostOf(urlString: string): string {
    try {
      const u = url.URL.parseURL(urlString);
      return u.hostname;
    } catch (e) {
      return '';
    }
  }

  static cookieHeader(urlString: string): string {
    return HttpClient.jar.cookieHeaderForUrl(urlString);
  }

  static absorbCookies(urlString: string, setCookie: string): void {
    HttpClient.jar.absorbCookies(urlString, setCookie);
    HttpClient.saveJar();
  }

  /** 导入形如 "a=1; b=2" 的 Cookie 头（来自 ArkWeb 的 WebCookieManager）。 */
  static importCookieHeader(urlString: string, header: string): void {
    HttpClient.jar.importCookieHeader(urlString, header);
  }

  static clearCookies(): void {
    HttpClient.jar.clear();
    Prefs.putString(KEY_COOKIE_JAR, '');
  }

  /** 只清某个主机的 Cookie（保留其他站点的会话）。 */
  static clearHostCookies(host: string): void {
    HttpClient.jar.clearHost(host);
    HttpClient.saveJar();
  }

  /** 把 Cookie Jar 序列化到本地，避免重启 App 后丢失校园会话。 */
  static saveJar(): void {
    Prefs.putString(KEY_COOKIE_JAR, JSON.stringify(HttpClient.jar.snapshotForStorage()));
  }

  static restoreJar(): void {
    const raw = Prefs.getString(KEY_COOKIE_JAR, '');
    if (raw.length === 0) {
      return;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, Record<string, string>>;
      HttpClient.jar.restoreFromStorage(obj);
    } catch (e) {
      // 数据损坏则忽略，重新登录即可
    }
  }

  /** 用隔离会话里的指定主机 Cookie 原子替换全局会话，并落盘。 */
  static commitHostsFrom(source: CookieJar, hosts: string[]): void {
    for (const host of hosts) {
      HttpClient.jar.replaceHostFrom(host, source);
    }
    HttpClient.saveJar();
  }

  static currentJar(): CookieJar {
    return HttpClient.jar;
  }

  /** 把全局 Jar 中某个主机的 Cookie 同步到 ArkWeb 的 Cookie 容器；返回写入的 Cookie 条数。 */
  static seedToWebView(host: string): number {
    let header = HttpClient.getCookieHeaderForHost(host);
    // 与原项目一致：根身份 Cookie 同时写入 ids 与 identity 两个身份域。
    if (header.length === 0 && host === 'identity.chd.edu.cn') {
      header = HttpClient.getCookieHeaderForHost('ids.chd.edu.cn');
    }
    if (header.length === 0) {
      return 0;
    }
    // 显式写出 Path / Secure / HttpOnly：configCookieSync 只有在同 host+path+name 时才会替换，
    // 且要覆盖 WebView 里旧的 HttpOnly JSESSIONID / CASTGC 必须在值里带 HttpOnly 属性。
    const targets: string[] = [''];
    if (host === 'ids.chd.edu.cn') {
      targets.push('/authserver');
    }
    let count = 0;
    for (const pair of header.split('; ')) {
      if (pair.indexOf('=') <= 0) {
        continue;
      }
      for (const suffix of targets) {
        const cookiePath = suffix.length > 0 ? suffix : '/';
        const target = `https://${host}${suffix}`;
        try {
          webview.WebCookieManager.configCookieSync(target,
            `${pair}; Path=${cookiePath}; Secure; HttpOnly`);
        } catch (e) {
          hilog.info(0x0000, 'MyCHU', 'seed cookie to webview failed host=%{public}s', host);
        }
      }
      count++;
    }
    return count;
  }

  static isLoggedInHint(): boolean {
    return HttpClient.jar.hostNames().indexOf('ids.chd.edu.cn') >= 0;
  }

  /** 把 jar 里某个主机的 Cookie 拼成 "k=v; k2=v2" 形式（用于同步回 ArkWeb）。 */
  static getCookieHeaderForHost(host: string): string {
    return HttpClient.jar.cookieHeaderForHost(host);
  }

  static async request(urlString: string, options: HttpOptions): Promise<HttpResult> {
    const jar: CookieJar = options.jar !== null ? options.jar : HttpClient.jar;
    const maxHops: number = options.maxHops > 0 ? options.maxHops : 8;
    let currentUrl = urlString;
    let method = options.method;
    let body = options.body;
    for (let hop = 0; hop < maxHops; hop++) {
      const headers: Record<string, string> = {
        'User-Agent': DEFAULT_UA,
        'Accept': 'text/html,application/json,application/xhtml+xml,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9'
      };
      for (const key of Object.keys(options.headers)) {
        headers[key] = options.headers[key];
      }
      const cookie = jar.cookieHeaderForUrl(currentUrl);
      if (cookie.length > 0) {
        headers['Cookie'] = cookie;
      }
      const req = http.createHttp();
      try {
        const res = await req.request(currentUrl, {
          method: method,
          header: headers,
          extraData: body.length > 0 ? body : undefined,
          expectDataType: http.HttpDataType.STRING,
          connectTimeout: options.connectTimeout,
          readTimeout: options.readTimeout,
          usingCache: false
        });
        const status = res.responseCode;
        const text = typeof res.result === 'string' ? res.result : JSON.stringify(res.result);
        if (res.cookies.length > 0) {
          jar.absorbCookies(currentUrl, res.cookies);
          if (jar === HttpClient.jar) {
            HttpClient.saveJar();
          }
        }
        if (status === 301 || status === 302 || status === 303 || status === 307 || status === 308) {
          const headerObj = res.header as Record<string, string>;
          let location = '';
          for (const key of Object.keys(headerObj)) {
            if (key.toLowerCase() === 'location') {
              location = headerObj[key];
              break;
            }
          }
          hilog.info(0x0000, 'MyCHU', 'http %{public}d -> location=%{public}s',
            status, location.length > 0 ? location.split('?')[0] : '(empty)');
          if (location.length > 0) {
            currentUrl = HttpClient.resolveUrl(currentUrl, location);
            // 浏览器语义：301/302/303 后的 POST 改为 GET；307/308 保持原方法和请求体。
            if (method === http.RequestMethod.POST &&
              (status === 301 || status === 302 || status === 303)) {
              method = http.RequestMethod.GET;
              body = '';
            }
            continue;
          }
        }
        const result: HttpResult = { status: status, body: text, location: currentUrl };
        return result;
      } catch (e) {
        const err = e as Error;
        hilog.warn(0x0000, 'MyCHU', 'http request exception url=%{public}s err=%{public}s',
          currentUrl.split('?')[0], err.message ?? '');
        return { status: 0, body: '', location: currentUrl };
      } finally {
        req.destroy();
      }
    }
    const failed: HttpResult = { status: 0, body: '', location: '' };
    return failed;
  }

  static resolveUrl(base: string, location: string): string {
    const loc = location.trim();
    if (loc.startsWith('http://') || loc.startsWith('https://')) {
      return loc;
    }
    try {
      const parsed = url.URL.parseURL(base);
      const origin = `${parsed.protocol}//${parsed.host}`;
      if (loc.startsWith('//')) {
        return `${parsed.protocol}${loc}`;
      }
      if (loc.startsWith('/')) {
        return `${origin}${loc}`;
      }
      // 相对路径：基于当前 URL 所在目录解析，并处理 "." 与 ".."。
      const basePath = parsed.pathname.length > 0 ? parsed.pathname : '/';
      const slash = basePath.lastIndexOf('/');
      const dir = slash >= 0 ? basePath.substring(0, slash + 1) : '/';
      const rawPath = loc.startsWith('?') || loc.startsWith('#') ? basePath + loc : dir + loc;
      const hashIdx = rawPath.indexOf('#');
      const fragment = hashIdx >= 0 ? rawPath.substring(hashIdx) : '';
      let pathPart = hashIdx >= 0 ? rawPath.substring(0, hashIdx) : rawPath;
      let queryPart = '';
      const queryIdx = pathPart.indexOf('?');
      if (queryIdx >= 0) {
        queryPart = pathPart.substring(queryIdx);
        pathPart = pathPart.substring(0, queryIdx);
      }
      const segments: string[] = pathPart.split('/');
      const out: string[] = [];
      for (const seg of segments) {
        if (seg === '.') {
          continue;
        }
        if (seg === '..') {
          if (out.length > 1) {
            out.pop();
          }
          continue;
        }
        out.push(seg);
      }
      let normalized = out.join('/');
      if (!normalized.startsWith('/')) {
        normalized = '/' + normalized;
      }
      return `${origin}${normalized}${queryPart}${fragment}`;
    } catch (e) {
      return loc;
    }
  }

  static async get(urlString: string, headers?: Record<string, string>): Promise<HttpResult> {
    const opts = new HttpOptions();
    opts.method = http.RequestMethod.GET;
    if (headers !== undefined) {
      opts.headers = headers;
    }
    return HttpClient.request(urlString, opts);
  }

  static async postForm(urlString: string, form: string, headers?: Record<string, string>): Promise<HttpResult> {
    const opts = new HttpOptions();
    opts.method = http.RequestMethod.POST;
    opts.body = form;
    opts.headers = { 'Content-Type': 'application/x-www-form-urlencoded' };
    if (headers !== undefined) {
      for (const key of Object.keys(headers)) {
        opts.headers[key] = headers[key];
      }
    }
    return HttpClient.request(urlString, opts);
  }
}