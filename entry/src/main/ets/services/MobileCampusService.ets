import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { http } from '@kit.NetworkKit';
import { Endpoints } from '../common/Endpoints';
import { HttpClient, HttpOptions, HttpResult } from '../common/HttpClient';
import { Prefs } from '../common/Prefs';

const TAG: string = 'MyCHU';
const KEY_TOKEN: string = 'mobile_campus_token_v1';
const KEY_USER_ID: string = 'mobile_campus_user_id_v1';
const KEY_USER_NAME: string = 'mobile_campus_user_name_v1';

export class MobileCampusFetchResult {
  ok: boolean = false;
  authError: boolean = false;
  message: string = '';
  data: Record<string, Object> | null = null;
}

export class TokenExchangeResult {
  ok: boolean = false;
  message: string = '';
  token: string = '';
}

/**
 * 移动校园（app.chd.edu.cn）会话与签名请求。
 * 对齐原项目：
 * - CampusServiceSessionService._exchangeMobileCampusCredential：
 *   统一身份移动授权 mobile_code → WMA 登录 → SDK 校验 → skipLogin → 业务 token；
 * - MobileCampusRequestSigner：sign = md5("appKey=GiITvn&param=<json>&secure=0&time=<ms>")。
 * 业务 API 全部为 JSON 体 + token 请求头（不使用 Cookie）。
 */
export class MobileCampusService {
  static token(): string {
    return Prefs.getString(KEY_TOKEN, '');
  }

  static clearToken(): void {
    Prefs.remove(KEY_TOKEN);
    Prefs.remove(KEY_USER_ID);
    Prefs.remove(KEY_USER_NAME);
  }

  static userId(): string {
    return Prefs.getString(KEY_USER_ID, '');
  }

  /** 从移动校园用户资料中读取真实姓名，优先 realName，避免把个性昵称当成姓名。 */
  static parseProfileName(map: Record<string, Object> | null): string {
    if (map === null) {
      return '';
    }
    const base = map['userBaseInfo'];
    if (base !== undefined && base !== null && typeof base === 'object' && !Array.isArray(base)) {
      const baseMap = base as Record<string, Object>;
      const keys: string[] = ['realName', 'name', 'nickName', 'nickname'];
      for (const key of keys) {
        const value = baseMap[key];
        if (typeof value === 'string') {
          const name = value.trim();
          if (name.length >= 2 && name.length <= 20 && !/^[0-9]+$/.test(name)) {
            return name;
          }
        }
      }
    }
    const nested: string[] = ['data', 'datas', 'profile', 'user'];
    for (const key of nested) {
      const value = map[key];
      if (value !== undefined && value !== null && typeof value === 'object' && !Array.isArray(value)) {
        const name = MobileCampusService.parseProfileName(value as Record<string, Object>);
        if (name.length > 0) {
          return name;
        }
      }
    }
    return '';
  }

  /** 用已保存的移动校园业务 token 拉取用户资料，返回真实姓名；没有 token 时返回空串。 */
  static async fetchUserProfileName(): Promise<string> {
    const cached = Prefs.getString(KEY_USER_NAME, '');
    const token = MobileCampusService.token();
    if (token.length === 0) {
      return cached;
    }
    const uidNum = parseInt(MobileCampusService.userId(), 10);
    if (isNaN(uidNum) || uidNum <= 0) {
      return cached;
    }
    try {
      const paramJson = `{"campusType":1,"userId":${uidNum},"parentUserName":null,"wxCode":null,"client":null,"openId":null}`;
      const body = await MobileCampusService.signedEnvelope(paramJson);
      const headers: Record<string, string> = {
        'Accept': 'application/json, text/plain, */*',
        'Accept-Language': 'cn',
        'Origin': 'file://',
        'X-Requested-With': 'com.lantu.MobileCampus.chd',
        'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 ' +
          '(KHTML, like Gecko) Version/4.0 Chrome/139.0 Mobile Safari/537.36 lantuMobilecampus lantuMC',
        'token': token
      };
      const res = await MobileCampusService.postRaw(
        Endpoints.mobileCampusUserInfo, body, 'application/json; charset=utf-8', headers);
      hilog.info(0x0000, TAG, 'mc userInfo status=%{public}d body=%{public}s',
        res.status, res.body.substring(0, Math.min(240, res.body.length)));
      if (res.status !== 200) {
        return cached;
      }
      const map = MobileCampusService.parseJsonRecord(res.body);
      if (map === null || MobileCampusService.isAuthFailure(map)) {
        return cached;
      }
      const state = MobileCampusService.toInt(map['msgState']);
      if (state !== 0 && state !== 1) {
        return cached;
      }
      const name = MobileCampusService.parseProfileName(map);
      if (name.length > 0) {
        Prefs.putString(KEY_USER_NAME, name);
        return name;
      }
    } catch (e) {
      hilog.info(0x0000, TAG, 'mc userInfo err %{public}s', JSON.stringify(e));
    }
    return cached;
  }

  static isAuthFailure(map: Record<string, Object>): boolean {
    const state = MobileCampusService.toInt(map['msgState']);
    if (state === 401 || state === 403) {
      return true;
    }
    if (state === 1) {
      return false;
    }
    const parts: string[] = [];
    const keys: string[] = ['msg', 'msgContent', 'message', 'error', 'errorMsg', 'errmsg'];
    for (const key of keys) {
      const v = map[key];
      if (v !== undefined && v !== null) {
        parts.push(`${v as Object}`);
      }
    }
    const message = parts.join(' ');
    const lower = message.toLowerCase();
    return lower.indexOf('login') >= 0 || lower.indexOf('session') >= 0 || lower.indexOf('token') >= 0 ||
      message.indexOf('登录') >= 0 || message.indexOf('凭证') >= 0 || message.indexOf('认证') >= 0 ||
      message.indexOf('无权限') >= 0 || message.indexOf('无权') >= 0 || message.indexOf('过期') >= 0;
  }

  static toInt(value: Object | undefined | null): number {
    if (value === undefined || value === null || typeof value === 'boolean') {
      return 0;
    }
    if (typeof value === 'number') {
      return value as number;
    }
    const parsed = parseInt(`${value as Object}`, 10);
    return isNaN(parsed) ? 0 : parsed;
  }

  static parseJsonRecord(body: string): Record<string, Object> | null {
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

  static async md5Hex(text: string): Promise<string> {
    const md = cryptoFramework.createMd('MD5');
    const encoder = new util.TextEncoder();
    const bytes = encoder.encodeInto(text);
    await md.update({ data: bytes });
    const out = await md.digest();
    let hex = '';
    for (let i = 0; i < out.data.length; i++) {
      const part = out.data[i].toString(16);
      hex += part.length < 2 ? `0${part}` : part;
    }
    return hex;
  }

  /** 计算签名信封 JSON 字符串。paramJson 必须与实际请求体中的 param 字符串完全一致。 */
  static async signedEnvelope(paramJson: string): Promise<string> {
    const time = Date.now();
    const canonical = `appKey=${Endpoints.mobileCampusSignAppKey}&param=${paramJson}&secure=0&time=${time}`;
    const sign = await MobileCampusService.md5Hex(canonical);
    const envelope: Record<string, Object> = {
      'appKey': Endpoints.mobileCampusSignAppKey,
      'param': paramJson,
      'time': time,
      'secure': 0,
      'sign': sign
    };
    return JSON.stringify(envelope);
  }

  static mobileHeaders(token: string): Record<string, string> {
    const headers: Record<string, string> = {
      'Accept': 'application/json, text/plain, */*',
      'Origin': 'file://',
      'X-Requested-With': 'com.lantu.MobileCampus.chd',
      'Referer': 'https://ids.chd.edu.cn/'
    };
    if (token.length > 0) {
      headers['token'] = token;
    }
    return headers;
  }

  static async postRaw(urlString: string, body: string, contentType: string,
    headers: Record<string, string>): Promise<HttpResult> {
    const opts = new HttpOptions();
    opts.method = http.RequestMethod.POST;
    opts.body = body;
    const merged: Record<string, string> = { 'Content-Type': contentType };
    for (const key of Object.keys(headers)) {
      merged[key] = headers[key];
    }
    opts.headers = merged;
    return HttpClient.request(urlString, opts);
  }

  static tokenFromParts(value: Object | undefined | null): string {
    if (value === undefined || value === null || !Array.isArray(value)) {
      return '';
    }
    const arr = value as Object[];
    const parts: string[] = [];
    for (const item of arr) {
      parts.push(item === null || item === undefined ? '' : `${item as Object}`);
    }
    return parts.join('_');
  }

  static randomUuId(): string {
    let out = '';
    for (let i = 0; i < 8; i++) {
      const part = Math.floor(Math.random() * 256).toString(16);
      out += part.length < 2 ? `0${part}` : part;
    }
    return out;
  }

  static verifyParamJson(): string {
    return '{"campusType":1,"appKey":"86fe3650","appDomain":"https://app.chd.edu.cn","schoolId":138,' +
      '"wxCode":null,"client":null,"openId":null}';
  }

  static skipParamJson(uuId: string): string {
    return `{"campusType":1,"uuId":"${uuId}","wxCode":null,"client":null,"openId":null}`;
  }

  static calendarParamJson(xn: string, xq: number, historical: boolean): string {
    if (!historical) {
      return '{"campusType":1,"wxCode":null,"client":null,"openId":null}';
    }
    return `{"campusType":1,"xn":${JSON.stringify(xn)},"xq":${xq},"isChange":true,"wxCode":null,"client":null,"openId":null}`;
  }

  /**
   * 用统一身份移动授权回调里的 mobile_code 换取移动校园业务 token。
   */
  static async exchangeFromMobileCode(mobileCode: string): Promise<TokenExchangeResult> {
    const out = new TokenExchangeResult();
    try {
      // 1) WMA 登录（表单）
      const wmaBody = `mobileCode=${encodeURIComponent(mobileCode)}`;
      const wmaRes = await MobileCampusService.postRaw(
        Endpoints.mobileCampusWmaLogin,
        wmaBody,
        'application/x-www-form-urlencoded; charset=utf-8',
        MobileCampusService.mobileHeaders('')
      );
      hilog.info(0x0000, TAG, 'mc wma status=%{public}d body=%{public}s',
        wmaRes.status, wmaRes.body.substring(0, Math.min(280, wmaRes.body.length)));
      if (wmaRes.status !== 200) {
        out.message = `移动校园登录失败（HTTP ${wmaRes.status}）`;
        return out;
      }
      const wmaMap = MobileCampusService.parseJsonRecord(wmaRes.body);
      if (wmaMap === null) {
        out.message = '移动校园登录返回了无法识别的数据';
        return out;
      }
      const wmaToken = MobileCampusService.tokenFromParts(wmaMap['appToken']);
      if (wmaToken.length === 0) {
        out.message = '移动校园登录未返回会话令牌';
        return out;
      }

      // 2) SDK 校验
      const verifyBody = await MobileCampusService.signedEnvelope(MobileCampusService.verifyParamJson());
      const verifyRes = await MobileCampusService.postRaw(
        Endpoints.mobileCampusVerify,
        verifyBody,
        'application/json; charset=utf-8',
        MobileCampusService.mobileHeaders('')
      );
      hilog.info(0x0000, TAG, 'mc verify status=%{public}d body=%{public}s',
        verifyRes.status, verifyRes.body.substring(0, Math.min(280, verifyRes.body.length)));
      if (verifyRes.status !== 200) {
        out.message = `移动校园校验失败（HTTP ${verifyRes.status}）`;
        return out;
      }
      const verifyMap = MobileCampusService.parseJsonRecord(verifyRes.body);
      if (verifyMap === null || verifyMap['isValid'] !== true || MobileCampusService.toInt(verifyMap['msgState']) !== 1) {
        out.message = '移动校园 SDK 校验未通过';
        return out;
      }

      // 3) skipLogin 换取业务 token
      const uuId = MobileCampusService.randomUuId();
      const skipBody = await MobileCampusService.signedEnvelope(MobileCampusService.skipParamJson(uuId));
      const skipRes = await MobileCampusService.postRaw(
        Endpoints.mobileCampusSkipLogin,
        skipBody,
        'application/json; charset=utf-8',
        MobileCampusService.mobileHeaders(wmaToken)
      );
      hilog.info(0x0000, TAG, 'mc skip status=%{public}d body=%{public}s',
        skipRes.status, skipRes.body.substring(0, Math.min(280, skipRes.body.length)));
      if (skipRes.status !== 200) {
        out.message = `移动校园登录交换失败（HTTP ${skipRes.status}）`;
        return out;
      }
      const skipMap = MobileCampusService.parseJsonRecord(skipRes.body);
      if (skipMap === null) {
        out.message = '移动校园登录交换返回了无法识别的数据';
        return out;
      }
      const token = MobileCampusService.tokenFromParts(skipMap['token']);
      if (token.length === 0) {
        out.message = '移动校园未返回业务令牌';
        return out;
      }
      let userId = '';
      let userName = '';
      const baseInfo = skipMap['userBaseInfo'];
      if (baseInfo !== undefined && baseInfo !== null && typeof baseInfo === 'object' && !Array.isArray(baseInfo)) {
        const baseMap = baseInfo as Record<string, Object>;
        if (baseMap['userId'] !== undefined && baseMap['userId'] !== null) {
          userId = `${baseMap['userId'] as Object}`.trim();
        }
      }
      userName = MobileCampusService.parseProfileName(skipMap);
      Prefs.putString(KEY_TOKEN, token);
      if (userId.length > 0) {
        Prefs.putString(KEY_USER_ID, userId);
      }
      if (userName.length > 0) {
        Prefs.putString(KEY_USER_NAME, userName);
      }
      out.ok = true;
      out.token = token;
      out.message = '移动校园授权成功';
      hilog.info(0x0000, TAG, 'mc token ok userId=%{public}s len=%{public}d', userId, token.length);
      return out;
    } catch (e) {
      hilog.info(0x0000, TAG, 'mc exchange err %{public}s', JSON.stringify(e));
      out.message = '移动校园授权网络异常，请稍后重试';
      return out;
    }
  }

  /** 带签名的移动校园业务请求（POST JSON + token 头）。 */
  static async postSigned(urlString: string, paramJson: string, token: string): Promise<MobileCampusFetchResult> {
    const out = new MobileCampusFetchResult();
    try {
      const body = await MobileCampusService.signedEnvelope(paramJson);
      const res = await MobileCampusService.postRaw(
        urlString,
        body,
        'application/json; charset=utf-8',
        MobileCampusService.mobileHeaders(token)
      );
      hilog.info(0x0000, TAG, 'mc post url=%{public}s status=%{public}d body=%{public}s',
        urlString, res.status, res.body.substring(0, Math.min(260, res.body.length)));
      if (res.status === 401 || res.status === 403) {
        out.authError = true;
        out.message = '移动校园登录状态已失效，请重新登录后重试。';
        return out;
      }
      if (res.status >= 300 && res.status < 400) {
        out.authError = true;
        out.message = '移动校园登录状态已失效，请重新登录后重试。';
        return out;
      }
      if (res.status !== 200) {
        out.message = `移动校园服务返回 HTTP ${res.status}`;
        return out;
      }
      const map = MobileCampusService.parseJsonRecord(res.body);
      if (map === null) {
        const lower = res.body.toLowerCase();
        if (lower.indexOf('authserver/login') >= 0 || lower.indexOf('统一身份认证') >= 0 || lower.indexOf('<html') >= 0) {
          out.authError = true;
          out.message = '移动校园登录状态已失效，请重新登录后重试。';
          return out;
        }
        out.message = '移动校园返回了无法识别的数据';
        return out;
      }
      if (MobileCampusService.isAuthFailure(map)) {
        out.authError = true;
        out.message = '移动校园登录状态已失效，请重新登录后重试。';
        return out;
      }
      const state = MobileCampusService.toInt(map['msgState']);
      if (state !== 0 && state !== 1) {
        const msg = map['msg'] !== undefined && map['msg'] !== null ? `${map['msg'] as Object}` : '';
        out.message = msg.length > 0 ? `移动校园请求失败：${msg}` : `移动校园请求失败（${state}）`;
        return out;
      }
      const errcode = map['errcode'];
      if (errcode !== undefined && errcode !== null && `${errcode as Object}` !== '0') {
        const errmsg = map['errmsg'] !== undefined && map['errmsg'] !== null ? `${map['errmsg'] as Object}` : '';
        out.message = errmsg.length > 0 ? errmsg : '移动校园服务请求失败';
        return out;
      }
      out.ok = true;
      out.data = map;
      return out;
    } catch (e) {
      hilog.info(0x0000, TAG, 'mc post err %{public}s', JSON.stringify(e));
      out.message = '移动校园网络异常，请检查网络后重试';
      return out;
    }
  }

  static async fetchCalendarTerms(token: string): Promise<MobileCampusFetchResult> {
    return MobileCampusService.postSigned(
      Endpoints.mobileCampusCalendarTerms,
      MobileCampusService.calendarParamJson('', 0, false),
      token
    );
  }

  static async fetchCurrentCalendar(token: string): Promise<MobileCampusFetchResult> {
    return MobileCampusService.postSigned(
      Endpoints.mobileCampusCalendarData,
      MobileCampusService.calendarParamJson('', 0, false),
      token
    );
  }

  static async fetchHistoricalCalendar(token: string, xn: string, xq: number): Promise<MobileCampusFetchResult> {
    return MobileCampusService.postSigned(
      Endpoints.mobileCampusCalendarData,
      MobileCampusService.calendarParamJson(xn, xq, true),
      token
    );
  }

  // ---------- 通知公告（newsCampus/message） ----------

  /** 对齐原版 MobileCampusNoticeService.fetchListPage 的 param 字段顺序。 */
  static noticeListParamJson(offset: number, tagId: string, theme: string): string {
    const parts: string[] = ['"campusType":1'];
    if (tagId.length > 0) {
      parts.push(`"tagId":${JSON.stringify(tagId)}`);
      parts.push('"type":1');
    }
    if (theme.length > 0) {
      parts.push(`"theme":${JSON.stringify(theme)}`);
    }
    parts.push(`"offset":${offset}`);
    parts.push('"wxCode":null,"client":null,"openId":null');
    return `{${parts.join(',')}}`;
  }

  static noticeSimpleParamJson(): string {
    return '{"campusType":1,"wxCode":null,"client":null,"openId":null}';
  }

  static noticeSearchParamJson(theme: string): string {
    return `{"campusType":1,"theme":${JSON.stringify(theme)},"wxCode":null,"client":null,"openId":null}`;
  }

  static noticeDetailParamJson(messageId: string, tagId: string): string {
    const idNum = parseInt(messageId, 10);
    const safeId = isNaN(idNum) ? 0 : idNum;
    return `{"campusType":1,"messageInfo":{"isRead":0,"messageId":${safeId},"tagId":${JSON.stringify(tagId)}},` +
      '"wxCode":null,"client":null,"openId":null}';
  }

  static async fetchNoticeList(token: string, offset: number, tagId: string,
    theme: string): Promise<MobileCampusFetchResult> {
    const path = tagId.length > 0 ? 'getMessageListByTag.do' : 'getMessageList.do';
    return MobileCampusService.postSigned(
      `${Endpoints.mobileCampusMessageBase}/${path}`,
      MobileCampusService.noticeListParamJson(offset, tagId, theme),
      token
    );
  }

  static async fetchNoticeColumns(token: string): Promise<MobileCampusFetchResult> {
    return MobileCampusService.postSigned(
      `${Endpoints.mobileCampusMessageBase}/getMessageSummary.do`,
      MobileCampusService.noticeSimpleParamJson(),
      token
    );
  }

  static async searchNoticeGroups(token: string, theme: string): Promise<MobileCampusFetchResult> {
    return MobileCampusService.postSigned(
      `${Endpoints.mobileCampusMessageBase}/searchMessage.do`,
      MobileCampusService.noticeSearchParamJson(theme),
      token
    );
  }

  static async fetchNoticeDetail(token: string, messageId: string, tagId: string): Promise<MobileCampusFetchResult> {
    return MobileCampusService.postSigned(
      `${Endpoints.mobileCampusMessageBase}/getMessageInfo.do`,
      MobileCampusService.noticeDetailParamJson(messageId, tagId),
      token
    );
  }
}