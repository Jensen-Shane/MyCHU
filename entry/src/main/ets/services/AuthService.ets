import { hilog } from '@kit.PerformanceAnalysisKit';
import { HttpClient, HttpResult } from '../common/HttpClient';
import { Endpoints } from '../common/Endpoints';
import { Prefs } from '../common/Prefs';
import { CourseReminderService } from './CourseReminderService';
import { MobileCampusService } from './MobileCampusService';
import { SavedLoginCredentialService } from './SavedLoginCredentialService';
import { webview } from '@kit.ArkWeb';
import {
  IdentityProbeResult,
  IdentityProbeStatus,
  IdentityRecoveryOutcome,
  IdentitySilentLoginService
} from './IdentitySilentLoginService';

export interface LoginResult {
  ok: boolean;
  message: string;
}

export interface PortalProfile {
  uid: string;
  name: string;
  identity: string;
}

export interface IdentityProbe {
  status: IdentityProbeStatus;
  uid: string;
}

export enum SessionEnsureOutcome {
  VALID = 'valid',
  RECOVERED = 'recovered',
  RETRYABLE = 'retryable',
  REAUTH_REQUIRED = 'reauthRequired',
  NOT_LOGGED_IN = 'notLoggedIn'
}

export interface SessionEnsureResult {
  ok: boolean;
  outcome: SessionEnsureOutcome;
  message: string;
  retryable: boolean;
  needManualLogin: boolean;
}

const KEY_UID: string = 'account_uid';
const KEY_NAME: string = 'account_name';
const KEY_IDENTITY: string = 'account_identity';
const SESSION_CACHE_MS: number = 3 * 60 * 1000;
const SESSION_VALID_MESSAGE: string = '';
const NETWORK_RETRY_MESSAGE: string = '网络异常，暂时无法确认登录状态，请稍后重试';
const REAUTH_EXPIRED_MESSAGE: string = '登录会话已过期，请到“我的”重新登录以开启自动保活';
const REAUTH_CAPTCHA_MESSAGE: string = '学校统一身份认证要求验证码，请到登录页重新验证';
const REAUTH_INVALID_MESSAGE: string = '学校账号或密码可能已变更，请到登录页重新登录';

/**
 * 登录方式（对齐原项目 lib/pages/login_page.dart + identity_silent_login_service.dart）：
 * 1. ArkWeb 打开 https://ids.chd.edu.cn 官方统一身份认证页，由用户在学校页面上完成登录；
 * 2. 登录成功后从 Web 容器读取官方 Cookie（含 path 为 /authserver 的 CASTGC / JSESSIONID）；
 * 3. 用统一身份探针 personalInfo/common/getUserInfo（兜底 authserver/index.do）确认会话并取 uid；
 * 4. 带着统一身份会话访问门户，自动走 CAS 换票建立门户会话，再用 getLoginUser 补全姓名/身份。
 */
export class AuthService {
  private static lastVerifiedAt: number = 0;

  static isLoggedIn(): boolean {
    return Prefs.getString(KEY_UID, '').length > 0;
  }

  static uid(): string {
    return Prefs.getString(KEY_UID, '');
  }

  static displayName(): string {
    const name = Prefs.getString(KEY_NAME, '');
    return name.length > 0 ? name : Prefs.getString(KEY_UID, '');
  }

  static identity(): string {
    return Prefs.getString(KEY_IDENTITY, '');
  }

  static parseUid(body: string): string {
    try {
      const root = JSON.parse(body) as Record<string, Object>;
      const code = root['code'];
      if (code === undefined || code === null || code.toString() !== '0') {
        return '';
      }
      const datas = root['datas'];
      if (datas === undefined || datas === null || typeof datas !== 'object' || Array.isArray(datas)) {
        return '';
      }
      const uidRaw = (datas as Record<string, Object>)['uid'];
      if (uidRaw === undefined || uidRaw === null) {
        return '';
      }
      return uidRaw.toString().trim();
    } catch (e) {
      return '';
    }
  }

  /**
   * 已在 WebView 页面上下文里确认统一身份会话（与原版探针同款的子请求，由浏览器自动携带正确的路径 Cookie）后调用：
   * 保存学号等账号资料，并尽力通过门户 CAS 换票补全姓名/身份（失败不影响登录）。
   */
  static async finalizeVerifiedLogin(uid: string, nameHint: string, cookieHeader: string): Promise<LoginResult> {
    let accountId = uid.trim();
    try {
      HttpClient.clearCookies();
      if (cookieHeader.length > 0) {
        HttpClient.importCookieHeader(Endpoints.idsAuthBase, cookieHeader);
      }
      let name = nameHint.trim();
      let identity = '';
      const profile = await AuthService.fetchPortalProfile();
      if (profile !== null) {
        if (accountId.length === 0 && profile.uid.trim().length > 0) {
          accountId = profile.uid.trim();
        }
        if (AuthService.hasDisplayName(profile.name)) {
          name = profile.name;
        }
        identity = profile.identity;
      }
      if (accountId.length === 0) {
        return { ok: false, message: '已登录统一身份认证，但暂时没同步到学号，请点“重试读取”' };
      }
      const storedName = AuthService.hasDisplayName(name) ? name.trim() : '';
      Prefs.putString(KEY_UID, accountId);
      Prefs.putString(KEY_NAME, storedName);
      Prefs.putString(KEY_IDENTITY, identity);
      HttpClient.saveJar();
      AuthService.lastVerifiedAt = Date.now();
      IdentitySilentLoginService.resetRuntimeState();
      hilog.info(0x0000, 'MyCHU', 'login finalized uid=%{public}s hasName=%{public}d identity=%{public}s',
        accountId, storedName.length > 0 ? 1 : 0, identity);
      return { ok: true, message: '登录成功' };
    } catch (e) {
      return { ok: false, message: '保存登录状态失败，请重试' };
    }
  }

  /** 统一身份会话探针（三态）：只有明确未认证才返回 UNAUTHENTICATED，网络/5xx 返回 INDETERMINATE。 */
  static async probeIdentity(): Promise<IdentityProbe> {
    try {
      const probe: IdentityProbeResult = await IdentitySilentLoginService.probeWithJar(HttpClient.currentJar());
      hilog.info(0x0000, 'MyCHU', 'probe identity status=%{public}s uidLen=%{public}d',
        probe.status, probe.uid.length);
      return probe;
    } catch (e) {
      return { status: IdentityProbeStatus.INDETERMINATE, uid: '' };
    }
  }

  /**
   * 保证统一身份会话可用：3 分钟内复用成功结果；探针明确未认证时用保存的凭据静默重登。
   * 全程不修改 account_uid / isLoggedIn；网络异常返回可重试，不冒充“登录已失效”。
   */
  static async ensureSession(force: boolean = false): Promise<SessionEnsureResult> {
    if (!AuthService.isLoggedIn()) {
      return {
        ok: false,
        outcome: SessionEnsureOutcome.NOT_LOGGED_IN,
        message: '尚未登录，请先登录',
        retryable: false,
        needManualLogin: true
      };
    }
    if (!force && AuthService.lastVerifiedAt > 0 &&
      Date.now() - AuthService.lastVerifiedAt < SESSION_CACHE_MS) {
      return {
        ok: true,
        outcome: SessionEnsureOutcome.VALID,
        message: SESSION_VALID_MESSAGE,
        retryable: false,
        needManualLogin: false
      };
    }
    const probe: IdentityProbe = await AuthService.probeIdentity();
    if (probe.status === IdentityProbeStatus.AUTHENTICATED) {
      AuthService.lastVerifiedAt = Date.now();
      return {
        ok: true,
        outcome: SessionEnsureOutcome.VALID,
        message: SESSION_VALID_MESSAGE,
        retryable: false,
        needManualLogin: false
      };
    }
    if (probe.status === IdentityProbeStatus.INDETERMINATE) {
      return {
        ok: false,
        outcome: SessionEnsureOutcome.RETRYABLE,
        message: NETWORK_RETRY_MESSAGE,
        retryable: true,
        needManualLogin: false
      };
    }

    const recovery = await IdentitySilentLoginService.tryRecover();
    hilog.info(0x0000, 'MyCHU', 'ensureSession recovery outcome=%{public}s', recovery.outcome);
    switch (recovery.outcome) {
      case IdentityRecoveryOutcome.SUCCESS:
        AuthService.lastVerifiedAt = Date.now();
        if (!AuthService.hasDisplayName(Prefs.getString(KEY_NAME, ''))) {
          try {
            await AuthService.repairDisplayName();
          } catch (e) {
            hilog.info(0x0000, 'MyCHU', 'recovery name repair skipped');
          }
        }
        return {
          ok: true,
          outcome: SessionEnsureOutcome.RECOVERED,
          message: '已自动恢复登录',
          retryable: false,
          needManualLogin: false
        };
      case IdentityRecoveryOutcome.NO_SAVED_CREDENTIAL:
        return {
          ok: false,
          outcome: SessionEnsureOutcome.REAUTH_REQUIRED,
          message: REAUTH_EXPIRED_MESSAGE,
          retryable: false,
          needManualLogin: true
        };
      case IdentityRecoveryOutcome.CAPTCHA_REQUIRED:
        return {
          ok: false,
          outcome: SessionEnsureOutcome.REAUTH_REQUIRED,
          message: REAUTH_CAPTCHA_MESSAGE,
          retryable: false,
          needManualLogin: true
        };
      case IdentityRecoveryOutcome.INVALID_CREDENTIAL:
        return {
          ok: false,
          outcome: SessionEnsureOutcome.REAUTH_REQUIRED,
          message: REAUTH_INVALID_MESSAGE,
          retryable: false,
          needManualLogin: true
        };
      case IdentityRecoveryOutcome.COOLING_DOWN:
        return {
          ok: false,
          outcome: SessionEnsureOutcome.RETRYABLE,
          message: NETWORK_RETRY_MESSAGE,
          retryable: true,
          needManualLogin: false
        };
      case IdentityRecoveryOutcome.NETWORK_ERROR:
      default:
        return {
          ok: false,
          outcome: SessionEnsureOutcome.RETRYABLE,
          message: NETWORK_RETRY_MESSAGE,
          retryable: true,
          needManualLogin: false
        };
    }
  }

  /** 保证会话有效并同步 ids/identity Cookie 到 ArkWeb，供打开 WebView 前调用。 */
  static async ensureWebSession(force: boolean = false): Promise<SessionEnsureResult> {
    const result: SessionEnsureResult = await AuthService.ensureSession(force);
    if (result.ok) {
      HttpClient.seedToWebView('ids.chd.edu.cn');
      HttpClient.seedToWebView('identity.chd.edu.cn');
    }
    return result;
  }

  /** 页面落到学校登录页后的统一恢复入口：强制校验/静默重登并重新同步 WebView Cookie。 */
  static async recoverAfterRedirect(): Promise<SessionEnsureResult> {
    return AuthService.ensureWebSession(true);
  }

  /** 判断 WebView 当前 URL 是否落到了学校统一身份认证登录页。 */
  static isLoginRedirectUrl(urlString: string): boolean {
    if (urlString.indexOf('/authserver/login') < 0) {
      return false;
    }
    const host: string = HttpClient.hostOf(urlString).toLowerCase();
    return host === 'ids.chd.edu.cn' || host === 'identity.chd.edu.cn' ||
      urlString.indexOf('ids.chd.edu.cn/authserver/login') >= 0;
  }

  /** 在官方登录页完成登录后调用：确认统一身份会话，并补全门户资料。 */
  static async completeWebLogin(cookieHeader: string): Promise<LoginResult> {
    try {
      if (cookieHeader.length === 0) {
        return { ok: false, message: '没有读到登录结果，请返回登录页重新登录一次' };
      }
      HttpClient.clearCookies();
      HttpClient.importCookieHeader(Endpoints.idsAuthBase, cookieHeader);
      HttpClient.saveJar();
      const names: string[] = [];
      for (const part of cookieHeader.split(';')) {
        const eq = part.indexOf('=');
        if (eq > 0) {
          names.push(part.substring(0, eq).trim());
        }
      }
      hilog.info(0x0000, 'MyCHU', 'web login cookie names=%{public}s', names.join(','));

      const probe: IdentityProbe = await AuthService.probeIdentity();
      if (probe.status !== IdentityProbeStatus.AUTHENTICATED) {
        return {
          ok: false,
          message: probe.status === IdentityProbeStatus.INDETERMINATE ?
            '网络异常，暂时无法确认登录状态，请稍后重试' : '统一身份认证尚未完成，请完成登录后再试'
        };
      }

      let uid = probe.uid;
      let name = '';
      let identity = '';
      // 带着统一身份会话访问门户，CAS 会自动签发 service ticket 建立门户会话。
      const profile = await AuthService.fetchPortalProfile();
      if (profile !== null) {
        if (uid.length === 0) {
          uid = profile.uid;
        }
        name = AuthService.hasDisplayName(profile.name) ? profile.name : '';
        identity = profile.identity;
      }
      if (uid.length === 0) {
        return { ok: false, message: '暂时无法确认统一身份登录状态，请检查网络后重试' };
      }
      Prefs.putString(KEY_UID, uid);
      Prefs.putString(KEY_NAME, name);
      Prefs.putString(KEY_IDENTITY, identity);
      HttpClient.saveJar();
      AuthService.lastVerifiedAt = Date.now();
      IdentitySilentLoginService.resetRuntimeState();
      hilog.info(0x0000, 'MyCHU', 'web login ok uid=%{public}s hasName=%{public}d identity=%{public}s',
        uid, name.length > 0 ? 1 : 0, identity);
      return { ok: true, message: '登录成功' };
    } catch (e) {
      return { ok: false, message: '网络异常，请稍后重试' };
    }
  }

  /** 带着当前 Cookie Jar 访问门户，尝试通过 CAS 换票并读取门户账号资料。 */
  static async fetchPortalProfile(): Promise<PortalProfile | null> {
    try {
      await HttpClient.get(`${Endpoints.portalBase}/login`);
      const res: HttpResult = await HttpClient.get(
        `${Endpoints.portalGetLoginUser}?_t=${Date.now()}`,
        {
          'Accept': 'application/json, text/plain, */*',
          'X-Requested-With': 'XMLHttpRequest'
        }
      );
      if (res.status === 200 && res.body.length > 0) {
        return AuthService.parsePortalProfile(res.body);
      }
    } catch (portalError) {
      hilog.info(0x0000, 'MyCHU', 'portal profile fetch skipped');
    }
    return null;
  }

  static extractNameFromIdsInfo(body: string): string {
    try {
      const root = JSON.parse(body) as Record<string, Object>;
      const own = AuthService.extractDisplayName(root);
      if (own.length > 0) {
        return own;
      }
      const datas = root['datas'];
      if (datas !== undefined && datas !== null && typeof datas === 'object' && !Array.isArray(datas)) {
        return AuthService.extractDisplayName(datas as Record<string, Object>);
      }
    } catch (e) {
      // 忽略非 JSON 响应
    }
    return '';
  }

  /**
   * 旧版本登录可能把学号写进了 account_name，或者当时门户补全失败。
   * 启动时用已保存的会话依次尝试：门户资料 → 统一身份资料 → 移动校园资料，拿到姓名后自愈。
   */
  static async repairDisplayName(): Promise<boolean> {
    if (!AuthService.isLoggedIn() || AuthService.hasDisplayName(Prefs.getString(KEY_NAME, ''))) {
      return false;
    }
    const accountId = AuthService.uid();
    let name = '';
    let identity = AuthService.identity();
    const profile = await AuthService.fetchPortalProfile();
    if (profile !== null) {
      const candidate = profile.name.trim();
      if (candidate.length > 0 && candidate !== accountId && AuthService.hasDisplayName(candidate)) {
        name = candidate;
      }
      if (profile.identity.length > 0) {
        identity = profile.identity;
      }
    }
    if (name.length === 0) {
      try {
        const info: HttpResult = await HttpClient.get(Endpoints.idsUserInfo, {
          'Accept': 'application/json, text/plain, */*',
          'X-Requested-With': 'XMLHttpRequest'
        });
        if (info.status === 200) {
          const candidate = AuthService.extractNameFromIdsInfo(info.body);
          if (candidate.length > 0 && candidate !== accountId && AuthService.hasDisplayName(candidate)) {
            name = candidate;
          }
        }
      } catch (e) {
        hilog.info(0x0000, 'MyCHU', 'repair name via ids info failed');
      }
    }
    if (name.length === 0) {
      try {
        const candidate = await MobileCampusService.fetchUserProfileName();
        if (candidate.length > 0 && candidate !== accountId && AuthService.hasDisplayName(candidate)) {
          name = candidate;
        }
      } catch (e) {
        hilog.info(0x0000, 'MyCHU', 'repair name via mobile campus failed');
      }
    }
    if (name.length === 0) {
      hilog.info(0x0000, 'MyCHU', 'display name repair skipped: no source');
      return false;
    }
    if (!AuthService.applyDisplayName(name)) {
      hilog.info(0x0000, 'MyCHU', 'display name repair skipped: invalid name');
      return false;
    }
    if (identity.length > 0) {
      Prefs.putString(KEY_IDENTITY, identity);
    }
    hilog.info(0x0000, 'MyCHU', 'display name repaired');
    return true;
  }

  /** 校验并写入从页面或接口拿到的姓名；纯学号等占位值会被拒绝。 */
  static applyDisplayName(name: string): boolean {
    const trimmed = name.trim();
    if (!AuthService.hasDisplayName(trimmed) || trimmed === AuthService.uid()) {
      return false;
    }
    Prefs.putString(KEY_NAME, trimmed);
    return true;
  }

  static parsePortalProfile(body: string): PortalProfile | null {
    try {
      const root = JSON.parse(body) as Record<string, Object>;
      const errcode = root['errcode'];
      if (errcode !== undefined && errcode !== null && errcode.toString() !== '0') {
        return null;
      }
      const data = root['data'] !== undefined && root['data'] !== null ? root['data'] : root;
      return AuthService.deepFindProfile(data, 0);
    } catch (e) {
      return null;
    }
  }

  static deepFindProfile(node: Object | null | undefined, depth: number): PortalProfile | null {
    if (node === null || node === undefined || depth > 8) {
      return null;
    }
    if (Array.isArray(node)) {
      const arr = node as Object[];
      for (const item of arr) {
        const found = AuthService.deepFindProfile(item, depth + 1);
        if (found !== null) {
          return found;
        }
      }
      return null;
    }
    if (typeof node === 'object') {
      const map = node as Record<string, Object>;
      const uidRaw = map['userAccount'];
      if (typeof uidRaw === 'string' && uidRaw.trim().length > 0) {
        const profile: PortalProfile = {
          uid: uidRaw.trim(),
          name: AuthService.extractDisplayName(map),
          identity: AuthService.extractIdentity(map)
        };
        return profile;
      }
      for (const key of Object.keys(map)) {
        const child = map[key];
        if (child !== null && child !== undefined && typeof child === 'object') {
          const found = AuthService.deepFindProfile(child, depth + 1);
          if (found !== null) {
            return found;
          }
        }
      }
    }
    return null;
  }

  static hasDisplayName(name: string): boolean {
    const trimmed = name.trim();
    if (trimmed.length < 2 || trimmed.length > 20) {
      return false;
    }
    // 纯数字是学号占位，不是姓名。
    if (/^[0-9]+$/.test(trimmed)) {
      return false;
    }
    return trimmed !== '用户' && trimmed !== 'CHUer' && trimmed !== '我在长大用户' && trimmed !== '未知用户' &&
      trimmed !== '同学';
  }

  static extractDisplayName(map: Record<string, Object>): string {
    const keys: string[] = ['name', 'userName', 'cn', 'nickName', 'nickname', 'realname', 'realName'];
    for (const key of keys) {
      const value = map[key];
      if (typeof value === 'string' && AuthService.hasDisplayName(value)) {
        return value.trim();
      }
    }
    const nested: string[] = ['data', 'datas', 'profile', 'user', 'account'];
    for (const key of nested) {
      const value = map[key];
      if (value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value)) {
        const name = AuthService.extractDisplayName(value as Record<string, Object>);
        if (name.length > 0) {
          return name;
        }
      }
    }
    return '';
  }

  static extractIdentity(map: Record<string, Object>): string {
    const keys: string[] = ['categoryName', 'deptName'];
    for (const key of keys) {
      const value = map[key];
      if (typeof value === 'string' && value.trim().length > 0) {
        const label = AuthService.identityLabel(value.trim());
        if (label.length > 0) {
          return label;
        }
      }
    }
    const nested: string[] = ['data', 'datas', 'profile', 'user', 'account'];
    for (const key of nested) {
      const value = map[key];
      if (value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value)) {
        const identity = AuthService.extractIdentity(value as Record<string, Object>);
        if (identity.length > 0) {
          return identity;
        }
      }
    }
    return '';
  }

  static identityLabel(raw: string): string {
    const segments = raw.split(/[/／|｜>＞]/);
    const cleaned: string[] = [];
    for (const seg of segments) {
      const t = seg.trim();
      if (t.length > 0) {
        cleaned.push(t);
      }
    }
    const markers: string[] = [
      '博士后', '博士研究生', '硕士研究生', '研究生', '本科生', '专科生', '留学生', '交换生', '教职工', '教师', '职工', '学生'
    ];
    for (let i = cleaned.length - 1; i >= 0; i--) {
      for (const marker of markers) {
        if (cleaned[i].indexOf(marker) >= 0) {
          return cleaned[i];
        }
      }
    }
    if (cleaned.length > 1) {
      return cleaned[cleaned.length - 1];
    }
    return raw;
  }

  /** 手动退出登录：清空原生 Cookie、WebView Cookie、移动校园令牌、账号缓存与安全保存的自动登录凭据。 */
  static async logout(): Promise<void> {
    HttpClient.clearCookies();
    Prefs.remove(KEY_UID);
    Prefs.remove(KEY_NAME);
    Prefs.remove(KEY_IDENTITY);
    CourseReminderService.clearAll();
    MobileCampusService.clearToken();
    AuthService.lastVerifiedAt = 0;
    IdentitySilentLoginService.resetRuntimeState();
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (e) {
      hilog.info(0x0000, 'MyCHU', 'logout clear webview cookies failed');
    }
    await SavedLoginCredentialService.clear();
  }
}