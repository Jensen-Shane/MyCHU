import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CookieJar, HttpClient, HttpOptions, HttpResult } from '../common/HttpClient';
import { Endpoints } from '../common/Endpoints';
import { Prefs } from '../common/Prefs';
import { SavedLoginCredential, SavedLoginCredentialService } from './SavedLoginCredentialService';
import { IdentityLoginEncryptor } from './IdentityLoginEncryptor';

const TAG: string = 'MyCHU';
const KEY_ACCOUNT_UID: string = 'account_uid';
const COOLDOWN_MS: number = 2 * 60 * 1000;

export enum IdentityRecoveryOutcome {
  SUCCESS = 'success',
  NO_SAVED_CREDENTIAL = 'noSavedCredential',
  COOLING_DOWN = 'coolingDown',
  CAPTCHA_REQUIRED = 'captchaRequired',
  INVALID_CREDENTIAL = 'invalidCredential',
  NETWORK_ERROR = 'networkError'
}

export interface IdentitySilentLoginResult {
  outcome: IdentityRecoveryOutcome;
  detail: string;
}

export enum IdentityProbeStatus {
  AUTHENTICATED = 'authenticated',
  UNAUTHENTICATED = 'unauthenticated',
  INDETERMINATE = 'indeterminate'
}

export interface IdentityProbeResult {
  status: IdentityProbeStatus;
  uid: string;
}

export interface CasLoginForm {
  lt: string;
  execution: string;
  salt: string;
}

/**
 * 统一身份静默重登（对齐原项目 lib/services/identity_silent_login_service.dart）：
 * 1. 读取 Asset Store Kit 中保存的学号密码；
 * 2. 在独立 CookieJar 中 GET 登录页，解析 pwdFromId 的 lt / execution / pwdEncryptSalt；
 * 3. checkNeedCaptcha 预判验证码，需要则直接返回 captchaRequired；
 * 4. 复刻官方 encrypt.js 加密密码，POST 登录表单并手动跟随最多 12 跳；
 * 5. 用 getUserInfo（兜底 authserver/index.do）确认统一会话有效；
 * 6. 成功后才把新 Cookie 原子替换进全局 Jar、落盘、同步 WebView；
 * 7. 单飞 + 2 分钟失败冷却；networkError 绝不清除凭据或现有 Cookie，只有 invalidCredential 才清凭据。
 */
export class IdentitySilentLoginService {
  private static activeFlight: Promise<IdentitySilentLoginResult> | null = null;
  private static cooldownUntil: number = 0;

  static async tryRecover(): Promise<IdentitySilentLoginResult> {
    if (IdentitySilentLoginService.activeFlight !== null) {
      return IdentitySilentLoginService.activeFlight;
    }
    const flight: Promise<IdentitySilentLoginResult> = IdentitySilentLoginService.runFlight();
    IdentitySilentLoginService.activeFlight = flight;
    return flight;
  }

  private static async runFlight(): Promise<IdentitySilentLoginResult> {
    try {
      return await IdentitySilentLoginService.recoverInternal();
    } finally {
      IdentitySilentLoginService.activeFlight = null;
    }
  }

  static resetRuntimeState(): void {
    IdentitySilentLoginService.cooldownUntil = 0;
  }

  private static async recoverInternal(): Promise<IdentitySilentLoginResult> {
    const credential: SavedLoginCredential | null = await SavedLoginCredentialService.read();
    if (credential === null) {
      return { outcome: IdentityRecoveryOutcome.NO_SAVED_CREDENTIAL, detail: '未保存自动登录凭据' };
    }
    if (Date.now() < IdentitySilentLoginService.cooldownUntil) {
      return { outcome: IdentityRecoveryOutcome.COOLING_DOWN, detail: '刚失败过，稍后再试' };
    }
    let result: IdentitySilentLoginResult;
    try {
      result = await IdentitySilentLoginService.runHttpRecovery(credential);
    } catch (e) {
      hilog.warn(0x0000, TAG, 'silent login exception');
      result = { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '网络或登录页异常' };
    }
    switch (result.outcome) {
      case IdentityRecoveryOutcome.SUCCESS:
        IdentitySilentLoginService.cooldownUntil = 0;
        hilog.info(0x0000, TAG, 'identity silent login succeeded');
        break;
      case IdentityRecoveryOutcome.INVALID_CREDENTIAL:
        await SavedLoginCredentialService.clear();
        IdentitySilentLoginService.cooldownUntil = Date.now() + COOLDOWN_MS;
        hilog.warn(0x0000, TAG, 'identity silent login invalid credential, saved credential cleared');
        break;
      case IdentityRecoveryOutcome.CAPTCHA_REQUIRED:
      case IdentityRecoveryOutcome.NETWORK_ERROR:
        IdentitySilentLoginService.cooldownUntil = Date.now() + COOLDOWN_MS;
        hilog.warn(0x0000, TAG, 'identity silent login stopped outcome=%{public}s', result.outcome);
        break;
      default:
        break;
    }
    return result;
  }

  private static async runHttpRecovery(credential: SavedLoginCredential): Promise<IdentitySilentLoginResult> {
    const jar = new CookieJar();
    const loginUrl = Endpoints.idsAuthLogin;

    // 1. 登录页：拿表单隐藏字段与会话 Cookie。
    let pageRes: HttpResult;
    try {
      const pageOpts = new HttpOptions();
      pageOpts.method = http.RequestMethod.GET;
      pageOpts.jar = jar;
      pageOpts.maxHops = 4;
      pageOpts.connectTimeout = 8000;
      pageOpts.readTimeout = 12000;
      pageOpts.headers = {
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
      };
      pageRes = await HttpClient.request(loginUrl, pageOpts);
    } catch (e) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '登录页请求失败' };
    }
    if (pageRes.status !== 200) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '登录页请求失败' };
    }
    const formFields: CasLoginForm | null = IdentitySilentLoginService.parseLoginForm(pageRes.body);
    if (formFields === null) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '登录表单解析失败' };
    }

    // 2. 验证码预判：需要验证码时静默登录无法完成，不盲提交。
    const needCaptcha: boolean = await IdentitySilentLoginService.needsCaptcha(jar, credential.username);
    if (needCaptcha) {
      return { outcome: IdentityRecoveryOutcome.CAPTCHA_REQUIRED, detail: '统一身份认证要求验证码' };
    }

    // 3. 加密密码并提交账密登录表单。
    let encrypted: string;
    try {
      encrypted = await IdentityLoginEncryptor.encryptPassword(credential.password, formFields.salt);
    } catch (e) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '密码加密失败' };
    }
    const body = IdentitySilentLoginService.formUrlEncoded([
      ['username', credential.username],
      ['password', encrypted],
      ['captcha', ''],
      ['lt', formFields.lt],
      ['dllt', 'generalLogin'],
      ['cllt', 'userNameLogin'],
      ['execution', formFields.execution],
      ['_eventId', 'submit']
    ]);
    let postRes: HttpResult;
    try {
      const postOpts = new HttpOptions();
      postOpts.method = http.RequestMethod.POST;
      postOpts.body = body;
      postOpts.jar = jar;
      postOpts.maxHops = 12;
      postOpts.connectTimeout = 8000;
      postOpts.readTimeout = 12000;
      postOpts.headers = {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Origin': Endpoints.idsAuthBase,
        'Referer': loginUrl,
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
      };
      postRes = await HttpClient.request(loginUrl, postOpts);
    } catch (e) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '登录请求失败' };
    }
    if (postRes.status === 0) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '登录请求失败' };
    }
    // 鸿蒙 http.request 由系统自动跟随 3xx，且 POST 遇到跳转可能保留原方法导致落地页 405；
    // 因此只要最终正文不是登录表单或错误提示，就交给隔离 Jar 的统一会话探针做最终确认。
    const stillLoginBody: boolean = postRes.body.length === 0 ||
      IdentitySilentLoginService.hasLoginForm(postRes.body);
    const leftLoginPage: boolean = postRes.status >= 200 && postRes.status < 500 && !stillLoginBody;
    hilog.info(0x0000, TAG, 'silent login form result status=%{public}d leftLogin=%{public}s bodyLen=%{public}d',
      postRes.status, leftLoginPage ? 'true' : 'false', postRes.body.length);
    if (!leftLoginPage) {
      const failure = IdentitySilentLoginService.classifyPostLoginFailure(leftLoginPage, postRes.location, postRes.body);
      const outcome = failure !== null ? failure : IdentityRecoveryOutcome.NETWORK_ERROR;
      return { outcome: outcome, detail: '登录页未通过认证' };
    }

    // 4. 探针确认统一会话有效。
    const probe: IdentityProbeResult = await IdentitySilentLoginService.probeWithJar(jar);
    if (probe.status !== IdentityProbeStatus.AUTHENTICATED) {
      if (probe.status === IdentityProbeStatus.UNAUTHENTICATED) {
        return { outcome: IdentityRecoveryOutcome.INVALID_CREDENTIAL, detail: '统一会话探针未认证' };
      }
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '统一会话探针无法判定' };
    }
    const localUid: string = Prefs.getString(KEY_ACCOUNT_UID, '').trim();
    if (probe.uid.length > 0 && localUid.length > 0 && probe.uid !== localUid) {
      hilog.warn(0x0000, TAG, 'silent login uid mismatch, keep existing session');
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '静默登录账号与当前账号不一致' };
    }

    // 5. 原子替换全局 Cookie，落盘并同步 WebView。
    const idsHeader: string = jar.cookieHeaderForHost('ids.chd.edu.cn');
    if (idsHeader.length === 0) {
      return { outcome: IdentityRecoveryOutcome.NETWORK_ERROR, detail: '未收集到统一身份 Cookie' };
    }
    const hosts: string[] = ['ids.chd.edu.cn'];
    if (jar.cookieHeaderForHost('identity.chd.edu.cn').length > 0) {
      hosts.push('identity.chd.edu.cn');
    }
    HttpClient.commitHostsFrom(jar, hosts);
    HttpClient.seedToWebView('ids.chd.edu.cn');
    // identity 域没有独立 Cookie 时，seedToWebView 会把 ids 根身份 Cookie 同样写入 identity。
    HttpClient.seedToWebView('identity.chd.edu.cn');
    const rev = AppStorage.get<number>('accountRevision') ?? 0;
    AppStorage.setOrCreate('accountRevision', rev + 1);
    return { outcome: IdentityRecoveryOutcome.SUCCESS, detail: '已自动恢复登录' };
  }

  private static async needsCaptcha(jar: CookieJar, username: string): Promise<boolean> {
    const checkUrl = `${Endpoints.idsAuthBase}/authserver/checkNeedCaptcha.htl?username=${encodeURIComponent(username)}&_=${Date.now()}`;
    try {
      const opts = new HttpOptions();
      opts.method = http.RequestMethod.GET;
      opts.jar = jar;
      opts.maxHops = 4;
      opts.connectTimeout = 8000;
      opts.readTimeout = 12000;
      opts.headers = {
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': Endpoints.idsAuthLogin
      };
      const res = await HttpClient.request(checkUrl, opts);
      if (res.status !== 200 || res.body.length === 0) {
        return false;
      }
      const decoded = JSON.parse(res.body) as Record<string, Object>;
      return decoded['isNeed'] === true;
    } catch (e) {
      // 预判失败不阻断登录尝试，与参考实现一致。
      return false;
    }
  }

  /** 在独立会话 Jar 上验证统一身份会话，先 getUserInfo，兜底 authserver/index.do。 */
  static async probeWithJar(jar: CookieJar): Promise<IdentityProbeResult> {
    const primary: IdentityProbeResult = await IdentitySilentLoginService.probeUserInfo(jar);
    hilog.info(0x0000, TAG, 'silent login probe userinfo=%{public}s uidLen=%{public}d',
      primary.status, primary.uid.length);
    if (primary.status === IdentityProbeStatus.AUTHENTICATED) {
      return primary;
    }
    const secondary: IdentityProbeStatus = await IdentitySilentLoginService.probeAuthServerIndex(jar);
    hilog.info(0x0000, TAG, 'silent login probe index=%{public}s', secondary);
    return {
      status: IdentitySilentLoginService.combineProbeStatuses(primary.status, secondary),
      uid: primary.uid
    };
  }

  private static async probeUserInfo(jar: CookieJar): Promise<IdentityProbeResult> {
    try {
      const opts = new HttpOptions();
      opts.method = http.RequestMethod.GET;
      opts.jar = jar;
      opts.maxHops = 2;
      opts.connectTimeout = 8000;
      opts.readTimeout = 12000;
      opts.headers = {
        'Accept': 'application/json, text/plain, */*',
        'X-Requested-With': 'XMLHttpRequest'
      };
      const res = await HttpClient.request(Endpoints.idsUserInfo, opts);
      const status = IdentitySilentLoginService.classifyProbeResponse(res.status, res.location, res.body);
      let uid = '';
      if (status === IdentityProbeStatus.AUTHENTICATED) {
        uid = IdentitySilentLoginService.extractUid(res.body);
      }
      return { status: status, uid: uid };
    } catch (e) {
      return { status: IdentityProbeStatus.INDETERMINATE, uid: '' };
    }
  }

  private static async probeAuthServerIndex(jar: CookieJar): Promise<IdentityProbeStatus> {
    try {
      const opts = new HttpOptions();
      opts.method = http.RequestMethod.GET;
      opts.jar = jar;
      opts.maxHops = 2;
      opts.connectTimeout = 8000;
      opts.readTimeout = 12000;
      opts.headers = {
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
      };
      const res = await HttpClient.request(Endpoints.idsAuthIndex, opts);
      if (res.status === 0) {
        return IdentityProbeStatus.INDETERMINATE;
      }
      return IdentitySilentLoginService.classifyIndexResponse(res.status, res.location, res.body);
    } catch (e) {
      const err = e as Error;
      hilog.info(0x0000, TAG, 'silent login probe index request error=%{public}s', err.message ?? '');
      return IdentityProbeStatus.INDETERMINATE;
    }
  }

  static classifyProbeResponse(statusCode: number, location: string, body: string): IdentityProbeStatus {
    if (statusCode === 0) {
      return IdentityProbeStatus.INDETERMINATE;
    }
    if (statusCode >= 300 && statusCode < 400) {
      return location.indexOf('/authserver/login') >= 0 ?
        IdentityProbeStatus.UNAUTHENTICATED : IdentityProbeStatus.INDETERMINATE;
    }
    if (statusCode !== 200) {
      return IdentityProbeStatus.INDETERMINATE;
    }
    const text = body.trim();
    if (text.length === 0) {
      return IdentityProbeStatus.INDETERMINATE;
    }
    try {
      const decoded = JSON.parse(text) as Record<string, Object>;
      const code = IdentitySilentLoginService.valueText(decoded['code']);
      const message = IdentitySilentLoginService.valueText(decoded['message']);
      const datas = decoded['datas'];
      if (code === '0' && message === 'SUCCESS' && datas !== undefined && datas !== null &&
        typeof datas === 'object') {
        const uid = IdentitySilentLoginService.extractUid(text);
        if (uid.length > 0) {
          return IdentityProbeStatus.AUTHENTICATED;
        }
      }
      return IdentitySilentLoginService.looksLikeAuthFailure(decoded) ?
        IdentityProbeStatus.UNAUTHENTICATED : IdentityProbeStatus.INDETERMINATE;
    } catch (e) {
      // 非 JSON，继续按页面文案分类
    }
    const lower = text.toLowerCase();
    const markers: string[] = [
      'authserver/login', 'cas login', 'protocol/openid-connect',
      '统一身份认证', '未登录', '请先登录', '登录已失效', '登录过期', 'pwdfromid'
    ];
    for (const marker of markers) {
      if (lower.indexOf(marker) >= 0) {
        return IdentityProbeStatus.UNAUTHENTICATED;
      }
    }
    return IdentityProbeStatus.INDETERMINATE;
  }

  static classifyIndexResponse(statusCode: number, location: string, body: string): IdentityProbeStatus {
    if (statusCode >= 300 && statusCode < 400) {
      if (location.indexOf('/authserver/login') >= 0) {
        return IdentityProbeStatus.UNAUTHENTICATED;
      }
      if (location.indexOf('/personalInfo/personCenter') >= 0 ||
        location.indexOf('/personalInfo/personalMobile/index.html') >= 0) {
        return IdentityProbeStatus.AUTHENTICATED;
      }
      return IdentityProbeStatus.INDETERMINATE;
    }
    if (statusCode !== 200) {
      return IdentityProbeStatus.INDETERMINATE;
    }
    // 鸿蒙 http.request 会由系统自动跟随 3xx，最终落地页正文可区分登录页与个人中心。
    const lower = body.toLowerCase();
    if (lower.indexOf('pwdfromid') >= 0 || lower.indexOf('loginviewdiv') >= 0 ||
      lower.indexOf('authserver/login') >= 0 || lower.indexOf('统一身份认证') >= 0) {
      return IdentityProbeStatus.UNAUTHENTICATED;
    }
    if (lower.indexOf('/personalinfo/personalmobile') >= 0 || lower.indexOf('/personalinfo/personcenter') >= 0 ||
      lower.indexOf('个人中心') >= 0) {
      return IdentityProbeStatus.AUTHENTICATED;
    }
    return IdentityProbeStatus.INDETERMINATE;
  }

  static hasLoginForm(body: string): boolean {
    return body.indexOf('pwdFromId') >= 0 || body.indexOf('loginViewDiv') >= 0 || body.indexOf('login_submit') >= 0;
  }

  static combineProbeStatuses(primary: IdentityProbeStatus, secondary: IdentityProbeStatus): IdentityProbeStatus {
    if (primary === IdentityProbeStatus.AUTHENTICATED || secondary === IdentityProbeStatus.AUTHENTICATED) {
      return IdentityProbeStatus.AUTHENTICATED;
    }
    if (primary === IdentityProbeStatus.UNAUTHENTICATED || secondary === IdentityProbeStatus.UNAUTHENTICATED) {
      return IdentityProbeStatus.UNAUTHENTICATED;
    }
    return IdentityProbeStatus.INDETERMINATE;
  }

  static classifyPostLoginFailure(leftLoginPage: boolean, finalUri: string, body: string): IdentityRecoveryOutcome | null {
    if (leftLoginPage) {
      return null;
    }
    if (!IdentitySilentLoginService.isIdsLoginPage(finalUri)) {
      return IdentityRecoveryOutcome.NETWORK_ERROR;
    }
    if (IdentitySilentLoginService.containsAny(body, [
      '密码错误', '用户名或密码错误', '用户名密码有误', '用户名或密码有误', '密码有误',
      '非常用账号', '该账号异常', '登录失败'
    ])) {
      return IdentityRecoveryOutcome.INVALID_CREDENTIAL;
    }
    if (IdentitySilentLoginService.containsAny(body, [
      '验证码不能为空', '请输入正确验证码', '验证码错误', '验证码不正确', '验证码已失效',
      '请完成滑块验证', '滑块验证'
    ])) {
      return IdentityRecoveryOutcome.CAPTCHA_REQUIRED;
    }
    return IdentityRecoveryOutcome.NETWORK_ERROR;
  }

  /** 解析登录页 pwdFromId 表单中的 lt / execution / pwdEncryptSalt。 */
  static parseLoginForm(page: string): CasLoginForm | null {
    try {
      let scope = '';
      const formRe = /<form[^>]*id=["']pwdFromId["'][^>]*>([\s\S]*?)<\/form>/i;
      const m = formRe.exec(page);
      if (m !== null && m.length > 1) {
        scope = m[1];
      } else {
        const marker = page.indexOf('pwdFromId');
        if (marker < 0) {
          return null;
        }
        const openEnd = page.indexOf('>', marker);
        const closeStart = page.indexOf('</form>', openEnd);
        if (openEnd < 0 || closeStart < 0) {
          return null;
        }
        scope = page.substring(openEnd + 1, closeStart);
      }
      const saltTag = IdentitySilentLoginService.inputTagByAttr(scope, 'id', 'pwdEncryptSalt');
      if (saltTag.length === 0) {
        return null;
      }
      const salt = IdentitySilentLoginService.attrValue(saltTag, 'value');
      if (salt.length === 0) {
        return null;
      }
      const ltTag = IdentitySilentLoginService.inputTagByAttr(scope, 'name', 'lt');
      const executionTag = IdentitySilentLoginService.inputTagByAttr(scope, 'name', 'execution');
      const execution = executionTag.length > 0 ? IdentitySilentLoginService.attrValue(executionTag, 'value') : '';
      if (execution.length === 0) {
        return null;
      }
      const lt = ltTag.length > 0 ? IdentitySilentLoginService.attrValue(ltTag, 'value') : '';
      return { lt: lt, execution: execution, salt: salt };
    } catch (e) {
      return null;
    }
  }

  private static inputTagByAttr(scope: string, attr: string, value: string): string {
    const re = new RegExp('<input[^>]*' + attr + '=["\']' + value + '["\'][^>]*>', 'i');
    const m = re.exec(scope);
    return m !== null && m.length > 0 ? m[0] : '';
  }

  private static attrValue(tag: string, attr: string): string {
    const re = new RegExp(attr + '=["\']([^"\']*)["\']', 'i');
    const m = re.exec(tag);
    return m !== null && m.length > 1 ? IdentitySilentLoginService.decodeHtml(m[1].trim()) : '';
  }

  private static decodeHtml(text: string): string {
    return text.split('&amp;').join('&').split('&quot;').join('"').split('&#39;').join('\'').split('&lt;').join('<').split('&gt;').join('>');
  }

  private static extractUid(body: string): string {
    try {
      const decoded = JSON.parse(body) as Record<string, Object>;
      const datas = decoded['datas'];
      if (datas !== undefined && datas !== null && typeof datas === 'object') {
        const map = datas as Record<string, Object>;
        return IdentitySilentLoginService.valueText(map['uid']).trim();
      }
    } catch (e) {
      // 解析失败视为没有取到 uid
    }
    return '';
  }

  private static valueText(value: Object | undefined | null): string {
    if (value === undefined || value === null) {
      return '';
    }
    return `${value as Object}`;
  }

  private static looksLikeAuthFailure(decoded: Record<string, Object>): boolean {
    let raw = IdentitySilentLoginService.valueText(decoded['message']);
    if (raw.length === 0) {
      raw = IdentitySilentLoginService.valueText(decoded['msg']);
    }
    if (raw.length === 0) {
      raw = IdentitySilentLoginService.valueText(decoded['errmsg']);
    }
    const message = raw.toLowerCase();
    return IdentitySilentLoginService.containsAny(message, [
      'login', 'session', 'credential', 'token', '登录', '未登录', '认证', '凭证', '无权限', '无权', '权限不足'
    ]);
  }

  private static containsAny(text: string, markers: string[]): boolean {
    for (const marker of markers) {
      if (text.indexOf(marker) >= 0) {
        return true;
      }
    }
    return false;
  }

  static isIdsLoginPage(urlString: string): boolean {
    return HttpClient.hostOf(urlString) === 'ids.chd.edu.cn' &&
      urlString.indexOf('/authserver/login') >= 0;
  }

  private static formUrlEncoded(entries: Array<[string, string]>): string {
    const parts: string[] = [];
    for (const entry of entries) {
      parts.push(`${encodeURIComponent(entry[0])}=${encodeURIComponent(entry[1])}`);
    }
    return parts.join('&');
  }

  private static safeUrl(urlString: string): string {
    const idx = urlString.indexOf('?');
    return idx >= 0 ? urlString.substring(0, idx) : urlString;
  }
}