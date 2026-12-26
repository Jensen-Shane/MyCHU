import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Endpoints } from '../common/Endpoints';
import { HttpClient } from '../common/HttpClient';
import { Prefs } from '../common/Prefs';
import {
  RoomLocationNode,
  RoomOccupancyEvent,
  RoomQuery,
  RoomUsageSearchPage,
  RoomUsageStatus
} from '../model/Classroom';
import { RoomisParser } from './RoomisParser';

const TAG: string = 'MyCHU';
const KEY_TOKEN: string = 'roomis_token_v1';
const KEY_TOKEN_AT: string = 'roomis_token_at_v1';
const KEY_LOCATIONS: string = 'roomis_locations_v1';
const KEY_LOCATIONS_AT: string = 'roomis_locations_at_v1';
const KEY_PREFERRED_LOCATION: string = 'roomis_preferred_location_v1';
const TOKEN_TTL_MS: number = 25 * 60 * 1000;
const LOCATIONS_TTL_MS: number = 30 * 24 * 60 * 60 * 1000;
const ROOMIS_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0.6778.200 Mobile Safari/537.36';
const BROWSER_ACCEPT: string = 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8';

export class RawHttpResponse {
  status: number = 0;
  body: string = '';
  location: string = '';
  cookies: string = '';
}

export class RoomisTokenResult {
  token: string = '';
  authExpired: boolean = false;
  needsWebAuth: boolean = false;
  message: string = '';
}

export class RoomisLocationsResult {
  ok: boolean = false;
  authError: boolean = false;
  needsWebAuth: boolean = false;
  message: string = '';
  campuses: RoomLocationNode[] = [];
}

export class RoomisSearchResult {
  ok: boolean = false;
  authError: boolean = false;
  needsWebAuth: boolean = false;
  message: string = '';
  page: RoomUsageSearchPage = new RoomUsageSearchPage();
}

export class RoomisEventsResult {
  ok: boolean = false;
  authError: boolean = false;
  needsWebAuth: boolean = false;
  message: string = '';
  events: RoomOccupancyEvent[] = [];
}

/**
 * 空教室查询服务（对齐原项目 classroom_usage_service.dart + oidc_code_session.dart）：
 * 1. 复用统一身份认证 Cookie，以 roomis-h5 客户端走 OIDC 授权码流程，换取 identity 域 access_token；
 * 2. 再用 identity token 调 roomis.chd.edu.cn/identity/tokens 换业务 Bearer token；
 * 3. 用 Bearer token 访问 roomis-api.chd.edu.cn 的校区楼栋、教室检索与占用时段接口。
 */
export class RoomisService {
  static preferredLocationId(): string {
    return Prefs.getString(KEY_PREFERRED_LOCATION, '');
  }

  static savePreferredLocationId(locationId: string): void {
    Prefs.putString(KEY_PREFERRED_LOCATION, locationId);
  }

  static loadCachedLocations(): RoomLocationNode[] {
    const raw = Prefs.getString(KEY_LOCATIONS, '');
    if (raw.length === 0) {
      return [];
    }
    return RoomisService.filterSupportedCampuses(RoomisParser.parseCachedLocations(raw));
  }

  /** 自用版只保留渭水（北校区）的教室位置树。 */
  private static filterSupportedCampuses(campuses: RoomLocationNode[]): RoomLocationNode[] {
    const out: RoomLocationNode[] = [];
    for (const campus of campuses) {
      if (campus.name.indexOf('北校区') >= 0 || campus.name.indexOf('渭水') >= 0) {
        out.push(campus);
      }
    }
    return out.length > 0 ? out : campuses;
  }

  private static saveCachedLocations(campuses: RoomLocationNode[]): void {
    Prefs.putString(KEY_LOCATIONS, RoomisParser.serializeLocations(campuses));
    Prefs.putString(KEY_LOCATIONS_AT, `${Date.now()}`);
  }

  private static cachedLocationsFresh(): boolean {
    if (Prefs.getString(KEY_LOCATIONS, '').length === 0) {
      return false;
    }
    const at = parseInt(Prefs.getString(KEY_LOCATIONS_AT, '0'), 10);
    return !isNaN(at) && at > 0 && Date.now() - at < LOCATIONS_TTL_MS;
  }

  static resolveDefaultLocationId(campuses: RoomLocationNode[], storedLocationId: string): string {
    if (storedLocationId === '0') {
      return campuses.length === 1 ? campuses[0].id : '0';
    }
    if (storedLocationId.length > 0) {
      for (const campus of campuses) {
        if (campus.findById(storedLocationId) !== null) {
          return storedLocationId;
        }
      }
    }
    for (const campus of campuses) {
      if (campus.name.indexOf('北校区') >= 0 || campus.name.indexOf('渭水') >= 0) {
        return campus.id;
      }
    }
    return '0';
  }

  static cachedToken(): string {
    const token = Prefs.getString(KEY_TOKEN, '');
    if (token.length === 0) {
      return '';
    }
    const at = parseInt(Prefs.getString(KEY_TOKEN_AT, '0'), 10);
    if (isNaN(at) || at <= 0 || Date.now() - at >= TOKEN_TTL_MS) {
      return '';
    }
    return token;
  }

  private static saveToken(token: string): void {
    Prefs.putString(KEY_TOKEN, token);
    Prefs.putString(KEY_TOKEN_AT, `${Date.now()}`);
  }

  private static clearToken(): void {
    Prefs.remove(KEY_TOKEN);
    Prefs.remove(KEY_TOKEN_AT);
  }

  private static hostOf(urlString: string): string {
    return HttpClient.hostOf(urlString);
  }

  private static pathOf(urlString: string): string {
    const idx = urlString.indexOf('://');
    if (idx < 0) {
      return urlString;
    }
    const rest = urlString.substring(idx + 3);
    const slash = rest.indexOf('/');
    if (slash < 0) {
      return '/';
    }
    const pathAndQuery = rest.substring(slash);
    const q = pathAndQuery.indexOf('?');
    return q >= 0 ? pathAndQuery.substring(0, q) : pathAndQuery;
  }

  private static headerValueCI(header: Object, name: string): string {
    if (header === null || header === undefined || typeof header !== 'object') {
      return '';
    }
    const record = header as Record<string, Object>;
    const lowerName = name.toLowerCase();
    for (const key of Object.keys(record)) {
      if (key.toLowerCase() !== lowerName) {
        continue;
      }
      const value = record[key];
      if (typeof value === 'string') {
        return value as string;
      }
      if (Array.isArray(value)) {
        const arr = value as Object[];
        if (arr.length > 0 && arr[0] !== null && arr[0] !== undefined) {
          return `${arr[0] as Object}`;
        }
      }
    }
    return '';
  }

  private static async rawRequest(urlString: string, method: http.RequestMethod, headers: Record<string, string>,
    body: string, maxRedirects: number): Promise<RawHttpResponse> {
    const req = http.createHttp();
    const out = new RawHttpResponse();
    try {
      const options: http.HttpRequestOptions = {
        method: method,
        header: headers,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 18000,
        usingCache: false,
        maxRedirects: maxRedirects
      };
      if (body.length > 0) {
        options.extraData = body;
      }
      const res = await req.request(urlString, options);
      out.status = res.responseCode;
      if (typeof res.result === 'string') {
        out.body = res.result as string;
      } else if (res.result !== null && res.result !== undefined) {
        out.body = JSON.stringify(res.result);
      }
      out.location = RoomisService.headerValueCI(res.header, 'location');
      out.cookies = res.cookies !== undefined && res.cookies !== null ? res.cookies : '';
      return out;
    } finally {
      req.destroy();
    }
  }

  private static parseCookieHeader(header: string): Map<string, string> {
    const map = new Map<string, string>();
    if (header.length === 0) {
      return map;
    }
    for (const raw of header.split(';')) {
      const pair = raw.trim();
      const eq = pair.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name = pair.substring(0, eq).trim();
      const value = pair.substring(eq + 1).trim();
      if (name.length > 0 && value.length > 0) {
        map.set(name, value);
      }
    }
    return map;
  }

  private static absorbCookies(jar: Map<string, Map<string, string>>, urlString: string, rawCookies: string): void {
    if (rawCookies.length === 0) {
      return;
    }
    const host = RoomisService.hostOf(urlString);
    let cookies = jar.get(host);
    if (cookies === undefined) {
      cookies = new Map<string, string>();
      jar.set(host, cookies);
    }
    const attrNames: string[] = ['path', 'domain', 'expires', 'max-age', 'httponly', 'secure', 'samesite', 'priority', 'version'];
    for (const raw of rawCookies.split(';')) {
      const pair = raw.trim();
      const eq = pair.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name = pair.substring(0, eq).trim();
      const value = pair.substring(eq + 1).trim();
      if (name.length === 0 || value.length === 0 || attrNames.indexOf(name.toLowerCase()) >= 0) {
        continue;
      }
      cookies.set(name, value);
    }
  }

  private static jarCookieHeader(jar: Map<string, Map<string, string>>, urlString: string): string {
    const cookies = jar.get(RoomisService.hostOf(urlString));
    if (cookies === undefined || cookies.size === 0) {
      return '';
    }
    const parts: string[] = [];
    cookies.forEach((value: string, name: string) => {
      parts.push(`${name}=${value}`);
    });
    return parts.join('; ');
  }

  private static extractQueryParam(urlString: string, key: string): string {
    const re = new RegExp(`[?&]${key}=([^&#]+)`);
    const m = re.exec(urlString);
    if (m === null || m.length < 2) {
      return '';
    }
    try {
      return decodeURIComponent(m[1]).trim();
    } catch (e) {
      return m[1].trim();
    }
  }

  private static randomState(): string {
    let state = '';
    for (let i = 0; i < 32; i++) {
      state += Math.floor(Math.random() * 16).toString(16);
    }
    return state;
  }

  private static parseJsonRecord(body: string): Record<string, Object> | null {
    let raw = body;
    if (raw.length > 0 && raw.charCodeAt(0) === 0xFEFF) {
      raw = raw.substring(1);
    }
    try {
      const parsed = JSON.parse(raw) as Object;
      if (parsed === null || parsed === undefined || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return null;
      }
      return parsed as Record<string, Object>;
    } catch (e) {
      return null;
    }
  }

  static hasUsableToken(): boolean {
    return RoomisService.cachedToken().length > 0;
  }

  static buildOidcAuthUrl(state: string): string {
    return `${Endpoints.roomisOidcAuthorize}?client_id=roomis-h5` +
      `&redirect_uri=${encodeURIComponent(Endpoints.roomisOidcRedirect)}` +
      `&response_type=code&scope=openid&state=${encodeURIComponent(state)}`;
  }

  /**
   * 隐藏 Web 完成统一身份认证后拿到授权码，再在原生侧用授权码换 identity token，
   * 最后换教室平台业务 Bearer token。
   */
  static async completeWebAuth(code: string, returnedState: string,
    expectedState: string): Promise<RoomisTokenResult> {
    const result = new RoomisTokenResult();
    if (code.length === 0) {
      result.message = '统一身份认证未返回授权码，请重试。';
      return result;
    }
    if (returnedState.length === 0 || returnedState !== expectedState) {
      result.message = '统一身份认证校验参数不匹配，请重试。';
      return result;
    }
    try {
      const form = `grant_type=authorization_code&client_id=roomis-h5` +
        `&redirect_uri=${encodeURIComponent(Endpoints.roomisOidcRedirect)}` +
        `&code=${encodeURIComponent(code)}`;
      const tokenRes = await RoomisService.rawRequest(Endpoints.roomisOidcToken, http.RequestMethod.POST, {
        'Accept': 'application/json',
        'Content-Type': 'application/x-www-form-urlencoded'
      }, form, 3);
      hilog.info(0x0000, TAG, 'roomis web oidc token status=%{public}d bodyLen=%{public}d',
        tokenRes.status, tokenRes.body.length);
      if (tokenRes.status !== 200) {
        result.message = `身份令牌换取失败（HTTP ${tokenRes.status}）`;
        return result;
      }
      const tokenJson = RoomisService.parseJsonRecord(tokenRes.body);
      if (tokenJson === null) {
        result.message = '身份令牌响应格式异常';
        return result;
      }
      const identityTokenRaw = tokenJson['access_token'];
      const identityToken = typeof identityTokenRaw === 'string' ? (identityTokenRaw as string) : '';
      if (identityToken.length === 0) {
        result.message = '身份令牌换取失败，请重试。';
        return result;
      }
      const convertRes = await RoomisService.rawRequest(Endpoints.roomisIdentityTokens, http.RequestMethod.POST, {
        'Accept': 'application/json',
        'Authorization': `Bearer ${identityToken}`
      }, '', 3);
      hilog.info(0x0000, TAG, 'roomis token convert status=%{public}d bodyLen=%{public}d',
        convertRes.status, convertRes.body.length);
      if (convertRes.status !== 200) {
        result.message = `教室平台登录换取失败（HTTP ${convertRes.status}）`;
        return result;
      }
      const serviceJson = RoomisService.parseJsonRecord(convertRes.body);
      if (serviceJson === null) {
        result.message = '教室平台登录响应格式异常';
        return result;
      }
      const accessRaw = serviceJson['access_token'];
      const accessToken = typeof accessRaw === 'string' ? (accessRaw as string) : '';
      if (accessToken.length === 0) {
        result.message = '教室平台登录换取失败，请重试。';
        return result;
      }
      RoomisService.saveToken(accessToken);
      result.token = accessToken;
      return result;
    } catch (e) {
      hilog.warn(0x0000, TAG, 'roomis token network error err=%{public}s', JSON.stringify(e));
      result.message = '网络异常，无法连接教室平台，请稍后重试。';
      return result;
    }
  }

  private static async getToken(force: boolean): Promise<RoomisTokenResult> {
    if (!force) {
      const cached = RoomisService.cachedToken();
      if (cached.length > 0) {
        const result = new RoomisTokenResult();
        result.token = cached;
        return result;
      }
    }
    const result = new RoomisTokenResult();
    result.needsWebAuth = true;
    result.message = '正在登录学校教室平台…';
    return result;
  }

  private static async apiGet(urlString: string, token: string): Promise<RawHttpResponse> {
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'Authorization': `Bearer ${token}`,
      'User-Agent': ROOMIS_UA
    };
    return await RoomisService.rawRequest(urlString, http.RequestMethod.GET, headers, '', 4);
  }

  private static isAuthFailureBody(body: string): boolean {
    const lower = body.toLowerCase();
    return lower.indexOf('openid-connect') >= 0 || lower.indexOf('authserver') >= 0 ||
      body.indexOf('统一身份认证') >= 0 || lower.indexOf('login') >= 0;
  }

  private static async requestApi(urlString: string): Promise<RawHttpResponse | RoomisTokenResult> {
    const token = await RoomisService.getToken(false);
    if (token.token.length === 0) {
      return token;
    }
    let res = await RoomisService.apiGet(urlString, token.token);
    if (res.status === 401 || res.status === 403 || (res.status === 200 && RoomisService.isAuthFailureBody(res.body))) {
      hilog.info(0x0000, TAG, 'roomis api auth retry status=%{public}d', res.status);
      RoomisService.clearToken();
      const refreshed = await RoomisService.getToken(true);
      if (refreshed.token.length === 0) {
        return refreshed;
      }
      res = await RoomisService.apiGet(urlString, refreshed.token);
    }
    return res;
  }

  /** 校区 -> 楼栋树。 */
  static async fetchLocations(force: boolean): Promise<RoomisLocationsResult> {
    const cached = RoomisService.loadCachedLocations();
    if (!force && cached.length > 0 && RoomisService.cachedLocationsFresh()) {
      const result = new RoomisLocationsResult();
      result.ok = true;
      result.campuses = cached;
      return result;
    }
    const out = new RoomisLocationsResult();
    try {
      const res = await RoomisService.requestApi(Endpoints.roomisApiLocations);
      if (res instanceof RoomisTokenResult) {
        out.authError = res.authExpired;
        out.needsWebAuth = res.needsWebAuth;
        out.message = res.message;
        return out;
      }
      if (res.status !== 200) {
        const auth = res.status === 401 || res.status === 403 || RoomisService.isAuthFailureBody(res.body);
        out.authError = auth;
        out.message = auth ? '教室平台登录状态已失效，请重新登录后重试。' : `教室楼栋加载失败（HTTP ${res.status}）`;
        if (!auth && cached.length > 0) {
          out.ok = true;
          out.campuses = cached;
          out.message = '';
        }
        return out;
      }
      const campuses = RoomisService.filterSupportedCampuses(RoomisParser.parseLocations(res.body));
      hilog.info(0x0000, TAG, 'roomis locations ok campuses=%{public}d bodyLen=%{public}d',
        campuses.length, res.body.length);
      if (campuses.length > 0) {
        RoomisService.saveCachedLocations(campuses);
      }
      out.ok = true;
      out.campuses = campuses;
      return out;
    } catch (e) {
      hilog.warn(0x0000, TAG, 'roomis locations error');
      if (cached.length > 0) {
        out.ok = true;
        out.campuses = cached;
        return out;
      }
      out.message = '网络异常，教室楼栋暂时无法加载，请稍后重试。';
      return out;
    }
  }

  private static buildSearchUrl(query: RoomQuery, pageSize: number, pageIndex: number): string {
    let urlString = `${Endpoints.roomisApiSpacesSearch}?pageIndex=${pageIndex}&pageSize=${pageSize}`;
    const keyword = query.keyword.trim();
    if (keyword.length > 0) {
      urlString += `&keyWord=${encodeURIComponent(keyword)}`;
    } else {
      const buildingId = query.buildingId.length > 0 ? query.buildingId : '0';
      urlString += `&buildingId=${encodeURIComponent(buildingId)}` +
        `&date=${encodeURIComponent(query.date)}` +
        `&beginTime=${encodeURIComponent(query.beginTime)}` +
        `&endTime=${encodeURIComponent(query.endTime)}`;
      if (query.status === RoomUsageStatus.FREE) {
        urlString += '&spaceUseStatus=FREE';
      } else if (query.status === RoomUsageStatus.OCCUPIED) {
        urlString += '&spaceUseStatus=OCCUPIED';
      }
    }
    return urlString;
  }

  /** 分页查询教室。关键词非空时跨楼栋、不限制状态；状态=空闲时客户端再过滤掉非空闲项。 */
  static async searchSpaces(query: RoomQuery, pageSize: number, pageIndex: number): Promise<RoomisSearchResult> {
    const out = new RoomisSearchResult();
    const urlString = RoomisService.buildSearchUrl(query, pageSize, pageIndex);
    try {
      const res = await RoomisService.requestApi(urlString);
      if (res instanceof RoomisTokenResult) {
        out.authError = res.authExpired;
        out.needsWebAuth = res.needsWebAuth;
        out.message = res.message;
        return out;
      }
      if (res.status !== 200) {
        const auth = res.status === 401 || res.status === 403 || RoomisService.isAuthFailureBody(res.body);
        out.authError = auth;
        out.message = auth ? '教室平台登录状态已失效，请重新登录后重试。' : `教室查询失败（HTTP ${res.status}）`;
        return out;
      }
      const page = RoomisParser.parseSearchPage(res.body);
      const keyword = query.keyword.trim();
      if (keyword.length === 0 && query.status === RoomUsageStatus.FREE) {
        const filtered: RoomUsageSearchPage = new RoomUsageSearchPage();
        for (const item of page.items) {
          if (item.displayStatus() === RoomUsageStatus.FREE) {
            filtered.items.push(item);
          }
        }
        filtered.totalCount = page.totalCount;
        filtered.pageIndex = page.pageIndex;
        filtered.pageSize = page.pageSize;
        out.page = filtered;
      } else {
        out.page = page;
      }
      hilog.info(0x0000, TAG,
        'roomis search ok page=%{public}d size=%{public}d count=%{public}d total=%{public}d more=%{public}s kw=%{public}d',
        pageIndex, pageSize, out.page.items.length, out.page.totalCount, out.page.hasMore() ? '1' : '0', keyword.length);
      out.ok = true;
      return out;
    } catch (e) {
      hilog.warn(0x0000, TAG, 'roomis search error');
      out.message = '教室信息暂时无法加载，请稍后重试。';
      return out;
    }
  }

  /** 指定教室在 startDate~endDate（默认同一天）内的占用时段，并合并相邻同课节次。 */
  static async fetchSpaceEvents(spaceId: string, dateText: string): Promise<RoomisEventsResult> {
    const out = new RoomisEventsResult();
    const urlString = `${Endpoints.roomisApiSpaceEventsBase}/${encodeURIComponent(spaceId)}/events` +
      `?startDate=${encodeURIComponent(dateText)}&endDate=${encodeURIComponent(dateText)}`;
    try {
      const res = await RoomisService.requestApi(urlString);
      if (res instanceof RoomisTokenResult) {
        out.authError = res.authExpired;
        out.needsWebAuth = res.needsWebAuth;
        out.message = res.message;
        return out;
      }
      if (res.status !== 200) {
        const auth = res.status === 401 || res.status === 403 || RoomisService.isAuthFailureBody(res.body);
        out.authError = auth;
        out.message = auth ? '教室平台登录状态已失效，请重新登录后重试。' : `教室占用时段加载失败（HTTP ${res.status}）`;
        return out;
      }
      const parsed = RoomisParser.parseOccupancyEvents(res.body);
      out.events = RoomisParser.mergeAdjacentRoomEvents(parsed);
      hilog.info(0x0000, TAG, 'roomis events ok space=%{public}s date=%{public}s raw=%{public}d merged=%{public}d',
        spaceId, dateText, parsed.length, out.events.length);
      out.ok = true;
      return out;
    } catch (e) {
      hilog.warn(0x0000, TAG, 'roomis events error space=%{public}s', spaceId);
      out.message = '教室占用时段暂时无法加载，请稍后重试。';
      return out;
    }
  }
}