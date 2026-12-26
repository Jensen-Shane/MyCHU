import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { inputMethod } from '@kit.IMEKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  RoomLocationNode,
  RoomOccupancyEvent,
  RoomOccupancyEventType,
  RoomQuery,
  RoomUsageItem,
  RoomUsageSearchPage,
  RoomUsageStatus
} from '../model/Classroom';
import {
  RoomisEventsResult,
  RoomisLocationsResult,
  RoomisSearchResult,
  RoomisService
} from '../services/RoomisService';

const TAG: string = 'MyCHU';
const PAGE_SIZE: number = 20;
const PERIOD_SHORTCUTS: number[][] = [[1, 2], [3, 4], [5, 6], [7, 8], [9, 11]];
const WEISHUI_PERIODS: number[][] = [
  [510, 555], [560, 605], [625, 670], [675, 720], [840, 885],
  [890, 935], [955, 1000], [1005, 1050], [1140, 1185], [1190, 1235], [1240, 1285]
];
const SOUTH_PERIODS: number[][] = [
  [480, 525], [535, 580], [610, 655], [665, 710], [840, 885],
  [895, 940], [960, 1005], [1015, 1060], [1140, 1185], [1195, 1240], [1250, 1295]
];
const DURATION_KEYS: string[] = ['h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'end'];
const WEEKDAY_NAMES: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
const AUTH_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0.6778.200 Mobile Safari/537.36';
const AUTH_LOCATION_SCRIPT: string = `(function () {
  try {
    var hasLogin = false;
    try {
      hasLogin = !!document.querySelector('#pwdLoginDiv, #username, input[name="username"], input[type="password"]');
    } catch (e) {}
    return JSON.stringify({
      href: String(location.href || ''),
      hash: String(location.hash || ''),
      hasLogin: hasLogin
    });
  } catch (e) {
    return '';
  }
})()`;

function sleepMs(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

function unwrapAuthJs(raw: string): string | null {
  const text = raw.trim();
  if (text.length === 0 || text === 'null' || text === 'undefined') {
    return null;
  }
  try {
    const decoded = JSON.parse(text) as Object;
    if (typeof decoded === 'string') {
      return decoded as string;
    }
    return text;
  } catch (e) {
    return text;
  }
}

function authQueryParam(urlText: string, key: string): string {
  const re = new RegExp(`[?&]${key}=([^&#]+)`);
  const m = re.exec(urlText);
  if (m === null || m.length < 2) {
    return '';
  }
  try {
    return decodeURIComponent(m[1]).trim();
  } catch (e) {
    return m[1].trim();
  }
}

function buildAuthState(): string {
  let state = '';
  for (let i = 0; i < 32; i++) {
    state += Math.floor(Math.random() * 16).toString(16);
  }
  return state;
}

class PeriodRange {
  start: string = '';
  end: string = '';

  constructor(start: string, end: string) {
    this.start = start;
    this.end = end;
  }
}

class PageFetchOutcome {
  ok: boolean = false;
  authError: boolean = false;
  needsWebAuth: boolean = false;
  message: string = '';
  page: RoomUsageSearchPage | null = null;
}

function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

function formatMinutes(totalMinutes: number): string {
  return `${pad2(Math.floor(totalMinutes / 60))}:${pad2(totalMinutes % 60)}`;
}

function isoDate(date: Date): string {
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`;
}

function dateFromKey(key: string): Date {
  const parts = key.split('-');
  if (parts.length !== 3) {
    return new Date();
  }
  const y = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10);
  const d = parseInt(parts[2], 10);
  if (isNaN(y) || isNaN(m) || isNaN(d)) {
    return new Date();
  }
  return new Date(y, m - 1, d);
}

function addDaysKey(key: string, delta: number): string {
  const d = dateFromKey(key);
  d.setDate(d.getDate() + delta);
  return isoDate(d);
}

function diffDays(key: string, baseKey: string): number {
  const a = dateFromKey(key);
  const b = dateFromKey(baseKey);
  return Math.round((a.getTime() - b.getTime()) / (24 * 3600 * 1000));
}

function endForSpan(beginTime: string, key: string): string {
  if (key === 'end' || key === 'custom' || key.length < 2) {
    return '23:59';
  }
  const hours = parseInt(key.substring(1), 10);
  if (isNaN(hours) || hours <= 0) {
    return '23:59';
  }
  const parts = beginTime.split(':');
  if (parts.length !== 2) {
    return '23:59';
  }
  const startMinutes = parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10);
  const endMinutes = startMinutes + hours * 60;
  if (isNaN(endMinutes) || endMinutes >= 24 * 60) {
    return '23:59';
  }
  return formatMinutes(endMinutes);
}

function durationLabel(key: string): string {
  if (key === 'end') {
    return '至当日结束';
  }
  if (key === 'custom') {
    return '按节次';
  }
  const hours = parseInt(key.substring(1), 10);
  return isNaN(hours) ? '' : `${hours} 小时`;
}

@Entry
@Component
struct ClassroomPage {
  @StorageLink('isLoggedIn') loggedIn: boolean = false;
  @State campuses: RoomLocationNode[] = [];
  @State locationsLoading: boolean = true;
  @State locationsError: string = '';
  @State selectedLocationId: string = '0';
  @State storedLocationId: string = '';
  @State activeCampusId: string = '';

  @State todayKey: string = '';
  @State dateKey: string = '';
  @State beginTime: string = '';
  @State endTime: string = '';
  @State durationKey: string = 'h2';
  @State statusFilter: RoomUsageStatus | null = RoomUsageStatus.FREE;
  @State keyword: string = '';

  @State items: RoomUsageItem[] = [];
  @State pageIndex: number = 0;
  @State hasMore: boolean = false;
  @State itemsLoading: boolean = false;
  @State loadingMore: boolean = false;
  @State itemsError: string = '';
  @State itemsAuthError: boolean = false;
  @State loadMoreError: string = '';
  @State loadMoreAuthError: boolean = false;
  @State refreshing: boolean = false;
  @State submittedQuery: RoomQuery | null = null;
  @State dataRevision: number = 0;

  @State showLocationSheet: boolean = false;
  @State showTimeSheet: boolean = false;
  @State showStatusSheet: boolean = false;
  @State showInfoSheet: boolean = false;
  @State tempDateKey: string = '';
  @State tempBegin: string = '';
  @State tempEnd: string = '';
  @State tempDurationKey: string = 'h2';

  @State showDetail: boolean = false;
  @State detailRoom: RoomUsageItem | null = null;
  @State detailDateKey: string = '';
  @State detailEvents: RoomOccupancyEvent[] = [];
  @State detailLoading: boolean = false;
  @State detailError: string = '';
  @State detailAuthError: boolean = false;
  @State detailRevision: number = 0;

  @State showAuthWeb: boolean = false;
  @State authWebUrl: string = '';
  @State authPhaseText: string = '';

  private started: boolean = false;
  private locationsGen: number = 0;
  private spacesGen: number = 0;
  private detailGen: number = 0;
  private loginReturnReload: boolean = false;
  private afterLoginAction: string = 'list';

  private authCtl: webview.WebviewController = new webview.WebviewController();
  private authPolling: boolean = false;
  private authHandled: boolean = false;
  private authStartedAt: number = 0;
  private authExpectedState: string = '';
  private pendingAuthAction: string = 'reload';
  private authEnsureBusy: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    const now = new Date();
    this.todayKey = isoDate(now);
    this.applyDefaultRange(now);
    const stored = RoomisService.preferredLocationId();
    this.storedLocationId = stored;
    this.selectedLocationId = stored.length > 0 ? stored : '0';
    if (this.loggedIn) {
      this.initialize();
    } else {
      this.locationsLoading = false;
    }
  }

  onPageShow(): void {
    if (this.loginReturnReload) {
      this.loginReturnReload = false;
      if (this.afterLoginAction === 'detail' && this.showDetail && this.detailRoom !== null) {
        this.startDetailLoad(true);
      } else {
        this.initialize();
      }
      return;
    }
    if (!this.started && this.loggedIn) {
      this.initialize();
    }
  }

  onBackPress(): boolean {
    if (this.showDetail) {
      this.closeDetail();
      return true;
    }
    if (this.showLocationSheet) {
      this.showLocationSheet = false;
      return true;
    }
    if (this.showTimeSheet) {
      this.showTimeSheet = false;
      return true;
    }
    if (this.showStatusSheet) {
      this.showStatusSheet = false;
      return true;
    }
    if (this.showInfoSheet) {
      this.showInfoSheet = false;
      return true;
    }
    return false;
  }

  private applyDefaultRange(now: Date): void {
    this.dateKey = isoDate(now);
    const totalMinutes = now.getHours() * 60 + now.getMinutes();
    const rounded = ((totalMinutes + 29) - ((totalMinutes + 29) % 30));
    const startMinutes = Math.max(0, Math.min(23 * 60, rounded));
    this.beginTime = formatMinutes(startMinutes);
    this.durationKey = 'h2';
    this.endTime = endForSpan(this.beginTime, this.durationKey);
  }

  private async initialize(): Promise<void> {
    if (!this.loggedIn) {
      this.locationsLoading = false;
      return;
    }
    this.started = true;
    this.locationsLoading = true;
    if (!RoomisService.hasUsableToken()) {
      this.itemsLoading = true;
      this.beginRoomisAuth('reload');
      return;
    }
    const blocked = await this.loadLocations(false);
    if (blocked) {
      return;
    }
    await this.loadFirstPage(true);
  }

  private async loadLocations(force: boolean): Promise<boolean> {
    if (!this.loggedIn) {
      this.locationsLoading = false;
      return true;
    }
    const gen = ++this.locationsGen;
    this.locationsLoading = true;
    this.locationsError = '';
    const res: RoomisLocationsResult = await RoomisService.fetchLocations(force);
    if (gen !== this.locationsGen) {
      return false;
    }
    if (res.needsWebAuth) {
      this.itemsLoading = true;
      this.beginRoomisAuth('reload');
      return true;
    }
    this.locationsLoading = false;
    if (res.ok && res.campuses.length > 0) {
      this.campuses = res.campuses;
      const resolved = RoomisService.resolveDefaultLocationId(res.campuses, this.storedLocationId);
      this.selectedLocationId = resolved;
      this.storedLocationId = resolved;
      this.activeCampusId = this.resolveActiveCampusId();
      hilog.info(0x0000, TAG, 'classroom locations ok selected=%{public}s', resolved);
      return false;
    }
    this.locationsError = res.message.length > 0 ? res.message : '教室楼栋暂时无法加载，请稍后重试。';
    if (res.authError) {
      this.itemsError = res.message;
      this.itemsAuthError = true;
      this.itemsLoading = false;
    }
    return res.authError && res.campuses.length === 0;
  }

  private resolveActiveCampusId(): string {
    for (const campus of this.campuses) {
      if (campus.findById(this.selectedLocationId) !== null) {
        return campus.id;
      }
    }
    return this.campuses.length > 0 ? this.campuses[0].id : '';
  }

  private activeCampus(): RoomLocationNode | null {
    for (const campus of this.campuses) {
      if (campus.id === this.activeCampusId) {
        return campus;
      }
    }
    return this.campuses.length > 0 ? this.campuses[0] : null;
  }

  private activeCampusName(): string {
    const campus = this.activeCampus();
    return campus !== null ? campus.name : '';
  }

  private activeCampusBuildings(): RoomLocationNode[] {
    const campus = this.activeCampus();
    return campus !== null ? campus.children : [];
  }

  private currentQuery(): RoomQuery {
    const query = new RoomQuery();
    query.date = this.dateKey;
    query.beginTime = this.beginTime;
    query.endTime = this.endTime;
    query.buildingId = this.selectedLocationId.length > 0 ? this.selectedLocationId : '0';
    query.status = this.statusFilter;
    query.keyword = this.keyword.trim();
    return query;
  }

  private async fetchNextNonemptyPage(query: RoomQuery, startPage: number,
    gen: number): Promise<PageFetchOutcome> {
    let pageIdx = startPage;
    while (this.spacesGen === gen) {
      const res: RoomisSearchResult = await RoomisService.searchSpaces(query, PAGE_SIZE, pageIdx);
      if (this.spacesGen !== gen) {
        break;
      }
      const out = new PageFetchOutcome();
      if (!res.ok) {
        out.authError = res.authError;
        out.needsWebAuth = res.needsWebAuth;
        out.message = res.message;
        return out;
      }
      const page = res.page;
      if (page.hasMore() && page.pageIndex < pageIdx) {
        out.message = '教室查询分页未推进';
        return out;
      }
      if (page.items.length > 0 || !page.hasMore()) {
        out.ok = true;
        out.page = page;
        return out;
      }
      pageIdx = page.pageIndex + 1;
    }
    return new PageFetchOutcome();
  }

  private async loadFirstPage(clearExisting: boolean): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    const gen = ++this.spacesGen;
    const query = this.currentQuery();
    const isNewQuery = !query.sameAs(this.submittedQuery) || clearExisting;
    if (isNewQuery) {
      this.items = [];
      this.pageIndex = 0;
      this.hasMore = false;
    }
    this.submittedQuery = query;
    this.itemsLoading = true;
    this.loadingMore = false;
    this.itemsError = '';
    this.itemsAuthError = false;
    this.loadMoreError = '';
    this.loadMoreAuthError = false;
    const outcome = await this.fetchNextNonemptyPage(query, 1, gen);
    if (gen !== this.spacesGen) {
      return;
    }
    if (outcome.needsWebAuth) {
      this.loadingMore = false;
      this.beginRoomisAuth('reload');
      return;
    }
    this.itemsLoading = false;
    if (outcome.ok && outcome.page !== null) {
      this.items = outcome.page.items;
      this.pageIndex = outcome.page.pageIndex;
      this.hasMore = outcome.page.hasMore();
      this.dataRevision++;
    } else if (outcome.message.length > 0) {
      this.itemsError = outcome.message;
      this.itemsAuthError = outcome.authError;
    }
  }

  private async loadMore(): Promise<void> {
    if (!this.loggedIn || this.itemsLoading || this.loadingMore || !this.hasMore) {
      return;
    }
    const query = this.submittedQuery;
    if (query === null) {
      return;
    }
    const gen = this.spacesGen;
    const nextPage = this.pageIndex + 1;
    this.loadingMore = true;
    this.loadMoreError = '';
    this.loadMoreAuthError = false;
    const outcome = await this.fetchNextNonemptyPage(query, nextPage, gen);
    if (gen !== this.spacesGen) {
      return;
    }
    this.loadingMore = false;
    if (outcome.needsWebAuth) {
      this.beginRoomisAuth('reload');
      return;
    }
    if (outcome.ok && outcome.page !== null) {
      const seen = new Set<string>();
      const appended: RoomUsageItem[] = [];
      for (const old of this.items) {
        seen.add(old.id);
        appended.push(old);
      }
      for (const item of outcome.page.items) {
        if (!seen.has(item.id)) {
          seen.add(item.id);
          appended.push(item);
        }
      }
      this.items = appended;
      this.pageIndex = outcome.page.pageIndex;
      this.hasMore = outcome.page.hasMore();
      this.dataRevision++;
    } else if (outcome.message.length > 0) {
      this.loadMoreError = outcome.message;
      this.loadMoreAuthError = outcome.authError;
    }
  }

  private async refreshAll(): Promise<void> {
    if (!this.loggedIn || this.refreshing || this.itemsLoading || this.loadingMore) {
      return;
    }
    this.refreshing = true;
    const blocked = await this.loadLocations(true);
    if (!blocked) {
      await this.loadFirstPage(false);
    }
    this.refreshing = false;
  }

  private async beginRoomisAuth(action: string): Promise<void> {
    if (this.showAuthWeb || this.authEnsureBusy) {
      return;
    }
    this.pendingAuthAction = action;
    this.authEnsureBusy = true;
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    this.authEnsureBusy = false;
    if (!ensure.ok) {
      this.authGuard.promptIfNeeded(ensure);
      this.failRoomisAuth(ensure.message, true);
      return;
    }
    if (this.showAuthWeb) {
      return;
    }
    this.startRoomisAuthWeb(action);
  }

  private startRoomisAuthWeb(action: string): void {
    this.pendingAuthAction = action;
    this.authExpectedState = buildAuthState();
    this.authWebUrl = RoomisService.buildOidcAuthUrl(this.authExpectedState);
    this.authPhaseText = '正在登录学校教室平台…';
    this.authPolling = false;
    this.authHandled = false;
    this.authStartedAt = Date.now();
    this.authCtl = new webview.WebviewController();
    this.showAuthWeb = true;
    hilog.info(0x0000, TAG, 'classroom auth web start action=%{public}s', action);
  }

  private async recoverRoomisAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    const action = this.pendingAuthAction;
    this.showAuthWeb = false;
    this.authPhaseText = '正在自动恢复统一身份认证…';
    const res = await this.authGuard.recover(() => {
      this.startRoomisAuthWeb(action);
    });
    if (!res.ok) {
      this.authGuard.promptIfNeeded(res);
      this.failRoomisAuth(res.message, true);
    }
  }

  private onAuthPageBegin(urlText: string): void {
    if (!this.showAuthWeb || this.authHandled) {
      return;
    }
    if (urlText.indexOf('/login/identity') >= 0) {
      const code = authQueryParam(urlText, 'code');
      if (code.length > 0) {
        this.authHandled = true;
        this.handleAuthCallback(urlText);
      }
    }
  }

  private onAuthPageEnd(): void {
    if (!this.showAuthWeb || this.authHandled) {
      return;
    }
    this.pollAuthLocation();
  }

  private async pollAuthLocation(): Promise<void> {
    if (this.authPolling || this.authHandled) {
      return;
    }
    this.authPolling = true;
    const deadline = Date.now() + 25000;
    let logged = 0;
    try {
      while (Date.now() < deadline && this.showAuthWeb && !this.authHandled) {
        let href = '';
        let hash = '';
        let hasLogin = false;
        try {
          const raw = await this.authCtl.runJavaScript(AUTH_LOCATION_SCRIPT);
          const text = unwrapAuthJs(raw);
          if (text !== null && text.length > 0) {
            const obj = JSON.parse(text) as Record<string, Object>;
            href = obj['href'] === undefined || obj['href'] === null ? '' : `${obj['href'] as Object}`;
            hash = obj['hash'] === undefined || obj['hash'] === null ? '' : `${obj['hash'] as Object}`;
            hasLogin = obj['hasLogin'] === true;
          }
        } catch (e) {
          // 页面尚未就绪时继续轮询
        }
        if (logged < 8 && href.length > 0) {
          logged++;
          hilog.info(0x0000, TAG, 'classroom auth url=%{public}s hasLogin=%{public}s',
            href.substring(0, Math.min(180, href.length)), `${hasLogin}`);
        }
        const full = `${href}${hash}`;
        if (full.indexOf('/login/identity') >= 0) {
          const err = authQueryParam(full, 'error');
          const code = authQueryParam(full, 'code');
          if (err.length > 0) {
            this.authHandled = true;
            this.failRoomisAuth(`统一身份认证授权失败（${err}）`, false);
            return;
          }
          if (code.length > 0) {
            this.authHandled = true;
            this.handleAuthCallback(full);
            return;
          }
        }
        if (hasLogin && href.indexOf('ids.chd.edu.cn') >= 0 && href.indexOf('/authserver/login') >= 0 &&
          Date.now() - this.authStartedAt > 3500) {
          this.authHandled = true;
          this.recoverRoomisAuth();
          return;
        }
        await sleepMs(350);
      }
      if (this.showAuthWeb && !this.authHandled) {
        this.authHandled = true;
        this.failRoomisAuth('教室平台登录超时，请稍后重试。', false);
      }
    } catch (e) {
      if (this.showAuthWeb && !this.authHandled) {
        this.authHandled = true;
        this.failRoomisAuth('教室平台登录失败，请稍后重试。', false);
      }
    } finally {
      this.authPolling = false;
    }
  }

  private async handleAuthCallback(urlText: string): Promise<void> {
    this.authGuard.markHealthy();
    this.showAuthWeb = false;
    this.authPhaseText = '正在完成教室平台登录…';
    const code = authQueryParam(urlText, 'code');
    const returnedState = authQueryParam(urlText, 'state');
    const expectedState = this.authExpectedState;
    hilog.info(0x0000, TAG, 'classroom auth callback codeLen=%{public}d', code.length);
    const res = await RoomisService.completeWebAuth(code, returnedState, expectedState);
    if (res.token.length === 0) {
      this.failRoomisAuth(res.message.length > 0 ? res.message : '教室平台登录失败，请重试。', false);
      return;
    }
    hilog.info(0x0000, TAG, 'classroom auth token ok action=%{public}s', this.pendingAuthAction);
    this.authPhaseText = '';
    if (this.pendingAuthAction === 'detail' && this.showDetail && this.detailRoom !== null) {
      this.detailLoading = true;
      await this.startDetailLoad(true);
      return;
    }
    await this.reloadAfterAuth();
  }

  private async reloadAfterAuth(): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    this.itemsLoading = true;
    this.locationsLoading = true;
    this.loadingMore = false;
    this.refreshing = false;
    const blocked = await this.loadLocations(false);
    if (blocked) {
      return;
    }
    await this.loadFirstPage(true);
  }

  private failRoomisAuth(message: string, authExpired: boolean): void {
    this.showAuthWeb = false;
    this.authPhaseText = '';
    this.locationsLoading = false;
    this.itemsLoading = false;
    this.loadingMore = false;
    this.refreshing = false;
    this.detailLoading = false;
    this.locationsError = message;
    this.itemsError = message;
    this.itemsAuthError = authExpired;
    if (this.showDetail) {
      this.detailError = message;
      this.detailAuthError = authExpired;
    }
    hilog.info(0x0000, TAG, 'classroom auth fail: %{public}s', message);
  }

  private clearKeywordIfPresent(): void {
    if (this.keyword.length > 0) {
      this.keyword = '';
    }
  }

  private hideKeyboard(): void {
    try {
      inputMethod.getController().stopInputSession();
    } catch (e) {
      // 输入法未连接时忽略
    }
  }

  private submitKeyword(): void {
    this.hideKeyboard();
    this.loadFirstPage(true);
  }

  private clearKeywordSearch(): void {
    this.hideKeyboard();
    this.keyword = '';
    this.loadFirstPage(true);
  }

  private goLogin(fromDetail: boolean): void {
    this.loginReturnReload = true;
    this.afterLoginAction = fromDetail ? 'detail' : 'list';
    router.pushUrl({ url: 'pages/LoginPage' });
  }

  private locationLabel(): string {
    if (this.selectedLocationId === '0') {
      return '全部';
    }
    for (const campus of this.campuses) {
      const hit = campus.findById(this.selectedLocationId);
      if (hit !== null) {
        return hit.name;
      }
    }
    return this.campuses.length === 0 ? '全部' : '位置';
  }

  private dateDisplayLabel(): string {
    if (this.dateKey === this.todayKey) {
      return '今天';
    }
    if (this.dateKey === addDaysKey(this.todayKey, 1)) {
      return '明天';
    }
    const d = dateFromKey(this.dateKey);
    return `${d.getMonth() + 1}月${d.getDate()}日`;
  }

  private timeRangeLabel(): string {
    return `${this.dateDisplayLabel()} ${this.beginTime}–${this.endTime}`;
  }

  private statusDisplayLabel(): string {
    if (this.statusFilter === RoomUsageStatus.FREE) {
      return '空闲';
    }
    if (this.statusFilter === RoomUsageStatus.OCCUPIED) {
      return '占用';
    }
    return '全部';
  }

  private openLocationSheet(): void {
    if (this.campuses.length === 0 && !this.locationsLoading) {
      this.loadLocations(true);
    }
    this.activeCampusId = this.resolveActiveCampusId();
    this.showLocationSheet = true;
  }

  private chooseLocation(id: string): void {
    this.showLocationSheet = false;
    this.clearKeywordIfPresent();
    this.selectedLocationId = id;
    this.storedLocationId = id;
    RoomisService.savePreferredLocationId(id);
    this.loadFirstPage(true);
  }

  private openTimeSheet(): void {
    this.tempDateKey = this.dateKey;
    this.tempBegin = this.beginTime;
    this.tempEnd = this.endTime;
    this.tempDurationKey = this.durationKey;
    this.showTimeSheet = true;
  }

  private timeSheetDateList(): string[] {
    const out: string[] = [];
    for (let i = 0; i < 14; i++) {
      out.push(addDaysKey(this.todayKey, i));
    }
    return out;
  }

  private hasCustomTempDate(): boolean {
    return diffDays(this.tempDateKey, this.todayKey) < 0 || diffDays(this.tempDateKey, this.todayKey) > 13;
  }

  private sheetDateLabel(key: string): string {
    const diff = diffDays(key, this.todayKey);
    if (diff === 0) {
      return '今天';
    }
    if (diff === 1) {
      return '明天';
    }
    const d = dateFromKey(key);
    return `${d.getMonth() + 1}-${d.getDate()} ${WEEKDAY_NAMES[d.getDay()]}`;
  }

  private halfHourSlots(): string[] {
    const out: string[] = [];
    for (let hour = 0; hour < 24; hour++) {
      out.push(`${pad2(hour)}:00`);
      out.push(`${pad2(hour)}:30`);
    }
    return out;
  }

  private slotInitialIndex(): number {
    const slots = this.halfHourSlots();
    const idx = slots.indexOf(this.tempBegin);
    return idx >= 0 ? idx : 0;
  }

  private periodsForSelectedCampus(): number[][] {
    for (const campus of this.campuses) {
      if (campus.findById(this.selectedLocationId) !== null) {
        if (campus.name.indexOf('南校区') >= 0) {
          return SOUTH_PERIODS;
        }
        return WEISHUI_PERIODS;
      }
    }
    return WEISHUI_PERIODS;
  }

  private periodRange(startPeriod: number, endPeriod: number): PeriodRange | null {
    const periods = this.periodsForSelectedCampus();
    if (startPeriod < 1 || endPeriod > periods.length || endPeriod < startPeriod) {
      return null;
    }
    const start = periods[startPeriod - 1];
    const end = periods[endPeriod - 1];
    return new PeriodRange(formatMinutes(start[0]), formatMinutes(end[1]));
  }

  private rangeExists(startPeriod: number, endPeriod: number): boolean {
    return this.periodRange(startPeriod, endPeriod) !== null;
  }

  private rangeSelected(startPeriod: number, endPeriod: number): boolean {
    const range = this.periodRange(startPeriod, endPeriod);
    if (range === null) {
      return false;
    }
    return this.tempDurationKey === 'custom' && this.tempBegin === range.start && this.tempEnd === range.end;
  }

  private selectShortcut(startPeriod: number, endPeriod: number): void {
    const range = this.periodRange(startPeriod, endPeriod);
    if (range === null) {
      return;
    }
    this.tempBegin = range.start;
    this.tempEnd = range.end;
    this.tempDurationKey = 'custom';
  }

  private selectTempSlot(slot: string): void {
    this.tempBegin = slot;
    if (this.tempDurationKey === 'custom') {
      this.tempDurationKey = 'h2';
    }
    this.tempEnd = endForSpan(this.tempBegin, this.tempDurationKey);
  }

  private selectTempDuration(key: string): void {
    this.tempDurationKey = key;
    this.tempEnd = endForSpan(this.tempBegin, this.tempDurationKey);
  }

  private resetTempTime(): void {
    const now = new Date();
    const totalMinutes = now.getHours() * 60 + now.getMinutes();
    const rounded = ((totalMinutes + 29) - ((totalMinutes + 29) % 30));
    const startMinutes = Math.max(0, Math.min(23 * 60, rounded));
    this.tempDateKey = isoDate(now);
    this.tempBegin = formatMinutes(startMinutes);
    this.tempDurationKey = 'h2';
    this.tempEnd = endForSpan(this.tempBegin, this.tempDurationKey);
  }

  private confirmTempTime(): void {
    this.showTimeSheet = false;
    this.clearKeywordIfPresent();
    this.dateKey = this.tempDateKey;
    this.beginTime = this.tempBegin;
    this.endTime = this.tempEnd;
    this.durationKey = this.tempDurationKey;
    this.loadFirstPage(true);
  }

  private pickTempDate(): void {
    const today = dateFromKey(this.todayKey);
    const start = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 30);
    const end = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 180);
    DatePickerDialog.show({
      start: start,
      end: end,
      selected: dateFromKey(this.tempDateKey),
      onDateAccept: (value: Date) => {
        this.tempDateKey = isoDate(value);
      }
    });
  }

  private chooseStatus(status: RoomUsageStatus | null): void {
    this.showStatusSheet = false;
    this.clearKeywordIfPresent();
    this.statusFilter = status;
    this.loadFirstPage(true);
  }

  private openRoomDetail(item: RoomUsageItem): void {
    this.detailRoom = item;
    this.detailDateKey = this.dateKey;
    this.detailEvents = [];
    this.detailError = '';
    this.detailAuthError = false;
    this.showDetail = true;
    this.startDetailLoad(true);
  }

  private closeDetail(): void {
    this.detailGen++;
    this.showDetail = false;
    this.detailRoom = null;
    this.detailEvents = [];
    this.detailError = '';
    this.detailLoading = false;
  }

  private async startDetailLoad(clearExisting: boolean): Promise<void> {
    const room = this.detailRoom;
    if (room === null) {
      return;
    }
    if (!this.loggedIn) {
      this.detailLoading = false;
      this.detailError = '请先登录统一身份认证后查看教室占用。';
      this.detailAuthError = true;
      return;
    }
    const gen = ++this.detailGen;
    this.detailLoading = true;
    this.detailError = '';
    this.detailAuthError = false;
    if (clearExisting) {
      this.detailEvents = [];
    }
    const res: RoomisEventsResult = await RoomisService.fetchSpaceEvents(room.id, this.detailDateKey);
    if (gen !== this.detailGen) {
      return;
    }
    if (res.needsWebAuth) {
      this.beginRoomisAuth('detail');
      return;
    }
    this.detailLoading = false;
    if (res.ok) {
      this.detailEvents = res.events;
      this.detailRevision++;
    } else {
      this.detailError = res.message.length > 0 ? res.message : '教室占用时段暂时无法加载，请稍后重试。';
      this.detailAuthError = res.authError;
    }
  }

  private selectDetailDate(key: string): void {
    if (key === this.detailDateKey) {
      return;
    }
    this.detailDateKey = key;
    this.startDetailLoad(true);
  }

  private detailDateList(): string[] {
    const out: string[] = [];
    const quick: string[] = [];
    for (let i = 0; i < 7; i++) {
      quick.push(addDaysKey(this.todayKey, i));
    }
    if (quick.indexOf(this.detailDateKey) < 0) {
      out.push(this.detailDateKey);
    }
    for (const key of quick) {
      out.push(key);
    }
    return out;
  }

  private detailDateChipLabel(key: string): string {
    const diff = diffDays(key, this.todayKey);
    const d = dateFromKey(key);
    let prefix = WEEKDAY_NAMES[d.getDay()];
    if (diff === 0) {
      prefix = '今天';
    } else if (diff === 1) {
      prefix = '明天';
    }
    return `${prefix} ${d.getMonth() + 1}/${d.getDate()}`;
  }

  private pickDetailDate(): void {
    const today = dateFromKey(this.todayKey);
    const start = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 30);
    const end = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 180);
    DatePickerDialog.show({
      start: start,
      end: end,
      selected: dateFromKey(this.detailDateKey),
      onDateAccept: (value: Date) => {
        this.selectDetailDate(isoDate(value));
      }
    });
  }

  private roomSummary(room: RoomUsageItem): string {
    const parts: string[] = [];
    const location = room.locationText();
    if (location.length > 0) {
      parts.push(location);
    }
    if (room.capacity.length > 0 && room.capacity !== '0') {
      parts.push(`可容纳 ${room.capacity} 人`);
    }
    return parts.join(' · ');
  }

  private detailRoomName(): string {
    const room = this.detailRoom;
    return room !== null ? room.name : '';
  }

  private detailRoomSummary(): string {
    const room = this.detailRoom;
    return room !== null ? this.roomSummary(room) : '';
  }

  private statusChipText(status: RoomUsageStatus): string {
    if (status === RoomUsageStatus.FREE) {
      return '空闲';
    }
    if (status === RoomUsageStatus.OCCUPIED) {
      return '占用';
    }
    return '未知';
  }

  private statusChipFg(status: RoomUsageStatus): string {
    if (status === RoomUsageStatus.FREE) {
      return '#2E7D32';
    }
    if (status === RoomUsageStatus.OCCUPIED) {
      return '#B26A00';
    }
    return AppColor.textSecondary;
  }

  private statusChipBg(status: RoomUsageStatus): string {
    if (status === RoomUsageStatus.FREE) {
      return '#E6F4EA';
    }
    if (status === RoomUsageStatus.OCCUPIED) {
      return '#FFF3E0';
    }
    return AppColor.surfaceVariant;
  }

  private eventTypeLabel(type: RoomOccupancyEventType): string {
    if (type === RoomOccupancyEventType.TIMETABLE) {
      return '课程';
    }
    if (type === RoomOccupancyEventType.BOOKING) {
      return '预约';
    }
    if (type === RoomOccupancyEventType.EXAM) {
      return '考试';
    }
    return '占用';
  }

  private eventBadgeFg(type: RoomOccupancyEventType): string {
    if (type === RoomOccupancyEventType.TIMETABLE) {
      return AppColor.seedDark;
    }
    if (type === RoomOccupancyEventType.BOOKING) {
      return '#B26A00';
    }
    if (type === RoomOccupancyEventType.EXAM) {
      return AppColor.error;
    }
    return AppColor.textSecondary;
  }

  private eventBadgeBg(type: RoomOccupancyEventType): string {
    if (type === RoomOccupancyEventType.TIMETABLE) {
      return AppColor.brandLight;
    }
    if (type === RoomOccupancyEventType.BOOKING) {
      return '#FFF3E0';
    }
    if (type === RoomOccupancyEventType.EXAM) {
      return '#FFEBEE';
    }
    return AppColor.surfaceVariant;
  }

  private eventMeta(event: RoomOccupancyEvent): string {
    const parts: string[] = [];
    const who = event.teachers.length > 0 ? event.teachers.join('、') : event.organizerName;
    if (who.length > 0) {
      parts.push(who);
    }
    if (event.departmentName.length > 0) {
      parts.push(event.departmentName);
    }
    return parts.join(' · ');
  }

  private emptyMessage(): string {
    const query = this.submittedQuery;
    if (query !== null && query.keyword.length > 0) {
      return '未找到匹配的教室';
    }
    if (this.statusFilter === RoomUsageStatus.FREE) {
      return '该区域此时段暂无空教室';
    }
    return '该区域暂无教室数据';
  }

  @Builder
  private headerBar() {
    Row() {
      Text('‹')
        .fontSize(30)
        .fontColor(AppColor.text)
        .width(36)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          router.back();
        })
      Text('空教室查询')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('说明')
        .fontSize(13)
        .fontColor(AppColor.textSecondary)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.showInfoSheet = true;
        })
      if (this.refreshing || this.itemsLoading) {
        LoadingProgress()
          .width(18)
          .height(18)
          .color(AppColor.seed)
          .margin({ left: 2, right: 4 })
      }
      Button('刷新')
        .fontSize(12)
        .height(32)
        .padding({ left: 14, right: 14 })
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .margin({ left: 2 })
        .onClick(() => {
          this.refreshAll();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 14, top: 6, bottom: 6 })
  }

  @Builder
  private filterBar() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.map'))
            .fontSize(15)
            .fontColor([AppColor.seed])
          Text(this.locationLabel())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 78 })
          Text('▾')
            .fontSize(11)
            .fontColor(AppColor.textSecondary)
        }
        .height(42)
        .padding({ left: 10, right: 10 })
        .backgroundColor(AppColor.card)
        .borderRadius(14)
        .onClick(() => {
          this.openLocationSheet();
        })

        Row({ space: 4 }) {
          TextInput({ text: this.keyword, placeholder: '搜索教室编号或名称' })
            .fontSize(13.5)
            .placeholderFont({ size: 13.5 })
            .placeholderColor(AppColor.textTertiary)
            .height(42)
            .layoutWeight(1)
            .backgroundColor(Color.Transparent)
            .padding({ left: 10, right: 4 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((value: string) => {
              this.keyword = value;
            })
            .onSubmit(() => {
              this.submitKeyword();
            })
          if (this.keyword.length > 0) {
            Text('✕')
              .fontSize(13)
              .fontColor(AppColor.textTertiary)
              .padding({ left: 4, right: 4, top: 10, bottom: 10 })
              .onClick(() => {
                this.clearKeywordSearch();
              })
            Text('搜索')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.seed)
              .padding({ left: 4, right: 8, top: 10, bottom: 10 })
              .onClick(() => {
                this.submitKeyword();
              })
          }
        }
        .height(42)
        .layoutWeight(1)
        .backgroundColor(AppColor.card)
        .borderRadius(14)
      }
      .width('100%')

      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text('◷')
            .fontSize(14)
            .fontColor(AppColor.seed)
          Text(this.timeRangeLabel())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('▾')
            .fontSize(11)
            .fontColor(AppColor.textSecondary)
        }
        .height(40)
        .layoutWeight(1)
        .padding({ left: 12, right: 10 })
        .backgroundColor(AppColor.card)
        .borderRadius(14)
        .onClick(() => {
          this.openTimeSheet();
        })

        Row({ space: 2 }) {
          Text(this.statusDisplayLabel())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.statusFilter === null ? AppColor.textSecondary : AppColor.seed)
          Text('▾')
            .fontSize(11)
            .fontColor(AppColor.textSecondary)
        }
        .height(40)
        .padding({ left: 14, right: 10 })
        .backgroundColor(AppColor.card)
        .borderRadius(14)
        .onClick(() => {
          this.showStatusSheet = true;
        })
      }
      .width('100%')

      if (this.locationsError.length > 0 && this.campuses.length === 0) {
        Row() {
          Text(this.locationsError)
            .fontSize(12)
            .fontColor(AppColor.error)
            .layoutWeight(1)
          Text('重试')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.seed)
            .padding({ left: 8 })
            .onClick(() => {
              this.loadLocations(true);
            })
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .backgroundColor('#FFEBEE')
        .borderRadius(10)
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 4, bottom: 8 })
  }

  @Builder
  private roomCard(item: RoomUsageItem) {
    Row({ space: 12 }) {
      Stack() {
        Text('室')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
          .width(42)
          .height(42)
          .textAlign(TextAlign.Center)
          .backgroundColor(AppColor.brandLight)
          .borderRadius(12)
      }
      Column({ space: 4 }) {
        Text(item.name)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (item.locationText().length > 0) {
          Text(item.locationText())
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        if (item.capacity.length > 0 && item.capacity !== '0') {
          Text(`可容纳 ${item.capacity} 人`)
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.submittedQuery !== null && this.submittedQuery.keyword.length === 0) {
        Text(this.statusChipText(item.displayStatus()))
          .fontSize(11.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.statusChipFg(item.displayStatus()))
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .backgroundColor(this.statusChipBg(item.displayStatus()))
          .borderRadius(10)
      }
      Text('›')
        .fontSize(18)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 13, bottom: 13 })
    .backgroundColor(AppColor.card)
    .borderRadius(16)
    .onClick(() => {
      this.openRoomDetail(item);
    })
  }

  @Builder
  private listFooter() {
    Column({ space: 8 }) {
      if (this.loadingMore) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(AppColor.seed)
          Text('正在加载更多…')
            .fontSize(12.5)
            .fontColor(AppColor.textSecondary)
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .padding({ top: 8, bottom: 8 })
      } else if (this.loadMoreError.length > 0) {
        Text(this.loadMoreError)
          .fontSize(12)
          .fontColor(AppColor.error)
          .textAlign(TextAlign.Center)
          .width('100%')
        Row({ space: 12 }) {
          Button('重试')
            .fontSize(12)
            .height(32)
            .backgroundColor(AppColor.brandLight)
            .fontColor(AppColor.seed)
            .onClick(() => {
              this.loadMore();
            })
          if (this.loadMoreAuthError) {
            Button('重新登录')
              .fontSize(12)
              .height(32)
              .backgroundColor(AppColor.seed)
              .onClick(() => {
                this.goLogin(false);
              })
          }
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
      } else if (this.hasMore) {
        Button('加载更多')
          .fontSize(12.5)
          .height(36)
          .backgroundColor(AppColor.brandLight)
          .fontColor(AppColor.seed)
          .onClick(() => {
            this.loadMore();
          })
      } else {
        Text(`已显示全部 ${this.items.length} 间教室`)
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8, bottom: 8 })
      }
    }
    .width('100%')
    .padding({ top: 4, bottom: 24 })
  }

  @Builder
  private loadingBlock() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(40)
        .height(40)
        .color(AppColor.seed)
      Text(this.authPhaseText.length > 0 ? this.authPhaseText : '正在查询教室…')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
      Text('正在通过学校教室平台获取空教室信息。')
        .fontSize(12)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 46, bottom: 46, left: 24, right: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private errorBlock() {
    Column({ space: 12 }) {
      Text('空教室信息加载失败')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Text(this.itemsError.length > 0 ? this.itemsError : '请稍后重试')
        .fontSize(13)
        .fontColor(AppColor.error)
        .textAlign(TextAlign.Center)
        .lineHeight(19)
      Row({ space: 10 }) {
        Button('重新加载')
          .fontSize(14)
          .height(40)
          .backgroundColor(AppColor.seed)
          .onClick(() => {
            this.initialize();
          })
        if (this.itemsAuthError) {
          Button('重新登录')
            .fontSize(14)
            .height(40)
            .backgroundColor(AppColor.brandLight)
            .fontColor(AppColor.seed)
            .onClick(() => {
              this.goLogin(false);
            })
        }
      }
    }
    .width('100%')
    .padding({ top: 40, bottom: 40, left: 24, right: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private loginBlock() {
    Column({ space: 14 }) {
      Stack() {
        Text('室')
          .fontSize(24)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
          .width(56)
          .height(56)
          .textAlign(TextAlign.Center)
          .backgroundColor(AppColor.brandLight)
          .borderRadius(16)
      }
      Text('请先登录统一身份认证')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Text('空教室查询使用学校教室预约平台的数据，需要先完成统一身份认证。')
        .fontSize(12.5)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(19)
      Button('去登录')
        .fontSize(14)
        .height(40)
        .backgroundColor(AppColor.seed)
        .onClick(() => {
          this.goLogin(false);
        })
    }
    .width('100%')
    .padding({ top: 40, bottom: 40, left: 24, right: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private contentArea() {
    Column() {
      if (!this.loggedIn) {
        Column() {
          this.loginBlock()
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12 })
      } else if (this.itemsError.length > 0 && this.items.length === 0) {
        Column() {
          this.errorBlock()
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12 })
      } else if ((this.itemsLoading || this.submittedQuery === null) && this.items.length === 0) {
        Column() {
          this.loadingBlock()
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12 })
      } else if (this.items.length === 0) {
        Column({ space: 10 }) {
          Stack() {
            Text('空')
              .fontSize(24)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.textTertiary)
              .width(54)
              .height(54)
              .textAlign(TextAlign.Center)
              .backgroundColor(AppColor.surfaceVariant)
              .borderRadius(16)
          }
          Text(this.emptyMessage())
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
          Text('可尝试切换日期时段、放宽状态或选择其他教学楼')
            .fontSize(12)
            .fontColor(AppColor.textTertiary)
        }
        .width('100%')
        .padding({ top: 46, bottom: 46, left: 20, right: 20 })
        .backgroundColor(AppColor.card)
        .borderRadius(20)
        .margin({ left: 14, right: 14, top: 12 })
      } else {
        if (this.itemsError.length > 0) {
          Row() {
            Text(this.itemsError)
              .fontSize(12)
              .fontColor(AppColor.error)
              .layoutWeight(1)
            Text(this.itemsAuthError ? '重新登录' : '重试')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.seed)
              .padding({ left: 8 })
              .onClick(() => {
                if (this.itemsAuthError) {
                  this.goLogin(false);
                } else {
                  this.loadFirstPage(false);
                }
              })
          }
          .width('92%')
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor('#FFEBEE')
          .borderRadius(12)
          .margin({ left: 14, right: 14, top: 6, bottom: 2 })
        }
        List({ space: 10 }) {
          ForEach(this.items, (item: RoomUsageItem, index: number) => {
            ListItem() {
              this.roomCard(item)
            }
          }, (item: RoomUsageItem, index: number) =>
            `${this.dataRevision}|${index}|${item.id}|${item.status}|${item.name}|${this.submittedQuery?.keyword ?? ''}`)
          ListItem() {
            this.listFooter()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 14, right: 14, top: 10 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => {
          this.loadMore();
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private locationSheet() {
    if (this.showLocationSheet) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showLocationSheet = false;
          })
        Column({ space: 10 }) {
          Row() {
            Text('选择位置')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.showLocationSheet = false;
              })
          }
          .width('100%')

          if (this.locationsLoading && this.campuses.length === 0) {
            Column({ space: 10 }) {
              LoadingProgress()
                .width(32)
                .height(32)
                .color(AppColor.seed)
              Text('正在加载位置…')
                .fontSize(13)
                .fontColor(AppColor.textSecondary)
            }
            .width('100%')
            .height(150)
            .justifyContent(FlexAlign.Center)
          } else {
            if (this.campuses.length > 1) {
              Row() {
                Text('全部校区')
                  .fontSize(14.5)
                  .fontWeight(this.selectedLocationId === '0' ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.selectedLocationId === '0' ? AppColor.seed : AppColor.text)
                  .layoutWeight(1)
                if (this.selectedLocationId === '0') {
                  Text('✓')
                    .fontSize(14)
                    .fontColor(AppColor.seed)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 12, bottom: 12 })
              .backgroundColor(this.selectedLocationId === '0' ? AppColor.brandLight : AppColor.surfaceVariant)
              .borderRadius(12)
              .onClick(() => {
                this.chooseLocation('0');
              })
            }

            if (this.campuses.length > 1) {
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.campuses, (campus: RoomLocationNode) => {
                    Text(campus.name)
                      .fontSize(12.5)
                      .fontWeight(this.activeCampusId === campus.id ? FontWeight.Bold : FontWeight.Regular)
                      .fontColor(this.activeCampusId === campus.id ? Color.White : AppColor.textSecondary)
                      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                      .backgroundColor(this.activeCampusId === campus.id ? AppColor.seed : AppColor.surfaceVariant)
                      .borderRadius(16)
                      .onClick(() => {
                        this.activeCampusId = campus.id;
                      })
                  }, (campus: RoomLocationNode) => campus.id)
                }
                .padding({ left: 2, right: 2 })
              }
              .width('100%')
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }

            if (this.activeCampus() !== null) {
              List({ space: 6 }) {
                ListItem() {
                  Row() {
                    Text(`全部（${this.activeCampusName()}）`)
                      .fontSize(14.5)
                      .fontWeight(this.selectedLocationId === this.activeCampusId ? FontWeight.Bold : FontWeight.Regular)
                      .fontColor(this.selectedLocationId === this.activeCampusId ? AppColor.seed : AppColor.text)
                      .layoutWeight(1)
                    if (this.selectedLocationId === this.activeCampusId) {
                      Text('✓')
                        .fontSize(14)
                        .fontColor(AppColor.seed)
                    }
                  }
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 12, bottom: 12 })
                  .backgroundColor(this.selectedLocationId === this.activeCampusId ?
                    AppColor.brandLight : AppColor.surfaceVariant)
                  .borderRadius(12)
                  .onClick(() => {
                    this.chooseLocation(this.activeCampusId);
                  })
                }
                ForEach(this.activeCampusBuildings(), (building: RoomLocationNode) => {
                  ListItem() {
                    Row() {
                      Text(building.name)
                        .fontSize(14.5)
                        .fontWeight(this.selectedLocationId === building.id ? FontWeight.Bold : FontWeight.Regular)
                        .fontColor(this.selectedLocationId === building.id ? AppColor.seed : AppColor.text)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      if (this.selectedLocationId === building.id) {
                        Text('✓')
                          .fontSize(14)
                          .fontColor(AppColor.seed)
                      }
                    }
                    .width('100%')
                    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
                    .backgroundColor(this.selectedLocationId === building.id ?
                      AppColor.brandLight : AppColor.surfaceVariant)
                    .borderRadius(12)
                    .onClick(() => {
                      this.chooseLocation(building.id);
                    })
                  }
                }, (building: RoomLocationNode) => building.id)
              }
              .width('100%')
              .constraintSize({ maxHeight: 320 })
              .scrollBar(BarState.Off)
            }
          }
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16, bottom: 28 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private timeSheet() {
    if (this.showTimeSheet) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showTimeSheet = false;
          })
        Column({ space: 8 }) {
          Row() {
            Text('选择日期和时段')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.showTimeSheet = false;
              })
          }
          .width('100%')

          Scroll() {
            Row({ space: 8 }) {
              ForEach(PERIOD_SHORTCUTS, (pair: number[], index: number) => {
                if (this.rangeExists(pair[0], pair[1])) {
                  Text(`${pair[0]}–${pair[1]}节`)
                    .fontSize(12.5)
                    .fontWeight(this.rangeSelected(pair[0], pair[1]) ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(this.rangeSelected(pair[0], pair[1]) ? Color.White : AppColor.textSecondary)
                    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                    .backgroundColor(this.rangeSelected(pair[0], pair[1]) ? AppColor.seed : AppColor.surfaceVariant)
                    .borderRadius(16)
                    .onClick(() => {
                      this.selectShortcut(pair[0], pair[1]);
                    })
                }
              }, (pair: number[], index: number) => `${index}|${this.periodsForSelectedCampus().length}`)
            }
            .padding({ left: 2, right: 2 })
          }
          .width('100%')
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)

          Divider()
            .color(AppColor.divider)
            .strokeWidth(1)

          Row() {
            List() {
              if (this.hasCustomTempDate()) {
                ListItem() {
                  Row() {
                    Text(this.sheetDateLabel(this.tempDateKey))
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(AppColor.seed)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .height(42)
                  .padding({ left: 10, right: 10 })
                  .backgroundColor('rgba(10,92,173,0.10)')
                  .onClick(() => {
                  })
                }
              }
              ForEach(this.timeSheetDateList(), (key: string) => {
                ListItem() {
                  Row() {
                    Text(this.sheetDateLabel(key))
                      .fontSize(13.5)
                      .fontWeight(this.tempDateKey === key ? FontWeight.Bold : FontWeight.Regular)
                      .fontColor(this.tempDateKey === key ? AppColor.seed : AppColor.text)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .height(42)
                  .padding({ left: 10, right: 10 })
                  .backgroundColor(this.tempDateKey === key ? 'rgba(10,92,173,0.10)' : Color.Transparent)
                  .onClick(() => {
                    this.tempDateKey = key;
                  })
                }
              }, (key: string) => `d|${key}`)
              ListItem() {
                Row() {
                  Text('更多日期…')
                    .fontSize(13.5)
                    .fontColor(AppColor.seed)
                }
                .width('100%')
                .height(42)
                .padding({ left: 10, right: 10 })
                .onClick(() => {
                  this.pickTempDate();
                })
              }
            }
            .layoutWeight(4)
            .height(270)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)

            Divider()
              .vertical(true)
              .height(270)
              .color(AppColor.divider)

            List({ initialIndex: this.slotInitialIndex() }) {
              ForEach(this.halfHourSlots(), (slot: string) => {
                ListItem() {
                  Row() {
                    Text(slot)
                      .fontSize(13.5)
                      .fontWeight(this.tempBegin === slot ? FontWeight.Bold : FontWeight.Regular)
                      .fontColor(this.tempBegin === slot ? AppColor.seed : AppColor.text)
                  }
                  .width('100%')
                  .height(42)
                  .padding({ left: 12, right: 8 })
                  .backgroundColor(this.tempBegin === slot ? 'rgba(10,92,173,0.10)' : Color.Transparent)
                  .onClick(() => {
                    this.selectTempSlot(slot);
                  })
                }
              }, (slot: string) => `t|${slot}`)
            }
            .layoutWeight(3)
            .height(270)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)

            Divider()
              .vertical(true)
              .height(270)
              .color(AppColor.divider)

            List() {
              ForEach(DURATION_KEYS, (key: string) => {
                ListItem() {
                  Row() {
                    Text(durationLabel(key))
                      .fontSize(13.5)
                      .fontWeight(this.tempDurationKey === key ? FontWeight.Bold : FontWeight.Regular)
                      .fontColor(this.tempDurationKey === key ? AppColor.seed : AppColor.text)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .height(42)
                  .padding({ left: 10, right: 8 })
                  .backgroundColor(this.tempDurationKey === key ? 'rgba(10,92,173,0.10)' : Color.Transparent)
                  .onClick(() => {
                    this.selectTempDuration(key);
                  })
                }
              }, (key: string) => `u|${key}`)
            }
            .layoutWeight(3)
            .height(270)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          }
          .width('100%')
          .height(270)

          Divider()
            .color(AppColor.divider)
            .strokeWidth(1)

          Row({ space: 12 }) {
            Button('重置')
              .fontSize(14)
              .height(42)
              .layoutWeight(1)
              .backgroundColor(AppColor.surfaceVariant)
              .fontColor(AppColor.text)
              .onClick(() => {
                this.resetTempTime();
              })
            Button('确认')
              .fontSize(14)
              .height(42)
              .layoutWeight(1)
              .backgroundColor(AppColor.seed)
              .onClick(() => {
                this.confirmTempTime();
              })
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 24 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private statusSheet() {
    if (this.showStatusSheet) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showStatusSheet = false;
          })
        Column({ space: 8 }) {
          Row() {
            Text('教室状态')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.showStatusSheet = false;
              })
          }
          .width('100%')
          .padding({ bottom: 4 })

          Row() {
            Text('空闲')
              .fontSize(14.5)
              .fontWeight(this.statusFilter === RoomUsageStatus.FREE ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.statusFilter === RoomUsageStatus.FREE ? AppColor.seed : AppColor.text)
              .layoutWeight(1)
            if (this.statusFilter === RoomUsageStatus.FREE) {
              Text('✓')
                .fontSize(14)
                .fontColor(AppColor.seed)
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 12, bottom: 12 })
          .backgroundColor(this.statusFilter === RoomUsageStatus.FREE ? AppColor.brandLight : AppColor.surfaceVariant)
          .borderRadius(12)
          .onClick(() => {
            this.chooseStatus(RoomUsageStatus.FREE);
          })

          Row() {
            Text('全部')
              .fontSize(14.5)
              .fontWeight(this.statusFilter === null ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.statusFilter === null ? AppColor.seed : AppColor.text)
              .layoutWeight(1)
            if (this.statusFilter === null) {
              Text('✓')
                .fontSize(14)
                .fontColor(AppColor.seed)
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 12, bottom: 12 })
          .backgroundColor(this.statusFilter === null ? AppColor.brandLight : AppColor.surfaceVariant)
          .borderRadius(12)
          .onClick(() => {
            this.chooseStatus(null);
          })

          Row() {
            Text('占用')
              .fontSize(14.5)
              .fontWeight(this.statusFilter === RoomUsageStatus.OCCUPIED ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.statusFilter === RoomUsageStatus.OCCUPIED ? AppColor.seed : AppColor.text)
              .layoutWeight(1)
            if (this.statusFilter === RoomUsageStatus.OCCUPIED) {
              Text('✓')
                .fontSize(14)
                .fontColor(AppColor.seed)
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 12, bottom: 12 })
          .backgroundColor(this.statusFilter === RoomUsageStatus.OCCUPIED ? AppColor.brandLight : AppColor.surfaceVariant)
          .borderRadius(12)
          .onClick(() => {
            this.chooseStatus(RoomUsageStatus.OCCUPIED);
          })
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16, bottom: 28 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private infoSheet() {
    if (this.showInfoSheet) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showInfoSheet = false;
          })
        Column({ space: 12 }) {
          Row() {
            Text('数据说明')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.showInfoSheet = false;
              })
          }
          .width('100%')
          Text('数据由学校教室预约平台提供，仅供参考，请以实际为准。')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .lineHeight(21)
            .width('100%')
          Button('知道了')
            .fontSize(14)
            .height(42)
            .width('100%')
            .backgroundColor(AppColor.seed)
            .onClick(() => {
              this.showInfoSheet = false;
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 18, bottom: 28 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private occupancyEventCard(event: RoomOccupancyEvent) {
    Column({ space: 6 }) {
      Row() {
        Row({ space: 8 }) {
          Text(event.timeRangeLabel())
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.seed)
          if (event.slotLabel().length > 0) {
            Text(event.slotLabel())
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
          }
        }
        .layoutWeight(1)
        Text(this.eventTypeLabel(event.type))
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.eventBadgeFg(event.type))
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.eventBadgeBg(event.type))
          .borderRadius(999)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Text(event.title)
        .fontSize(15.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width('100%')

      if (this.eventMeta(event).length > 0) {
        Text(this.eventMeta(event))
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .backgroundColor(AppColor.card)
    .borderRadius(16)
  }

  @Builder
  private detailPage() {
    if (this.showDetail && this.detailRoom !== null) {
      Column() {
        Row() {
          Text('‹')
            .fontSize(30)
            .fontColor(AppColor.text)
            .width(36)
            .height(40)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.closeDetail();
            })
          Text(this.detailRoomName())
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.detailLoading) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(AppColor.seed)
              .margin({ left: 4, right: 4 })
          }
          Button('刷新')
            .fontSize(12)
            .height(32)
            .padding({ left: 14, right: 14 })
            .backgroundColor(AppColor.brandLight)
            .fontColor(AppColor.seed)
            .onClick(() => {
              if (!this.detailLoading) {
                this.startDetailLoad(false);
              }
            })
        }
        .width('100%')
        .padding({ left: 6, right: 14, top: 6, bottom: 6 })

        if (this.detailRoomSummary().length > 0) {
          Text(this.detailRoomSummary())
            .fontSize(12.5)
            .fontColor(AppColor.textSecondary)
            .width('100%')
            .padding({ left: 16, right: 16, top: 2, bottom: 4 })
        }

        Row({ space: 6 }) {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.detailDateList(), (key: string) => {
                Text(this.detailDateChipLabel(key))
                  .fontSize(12.5)
                  .fontWeight(this.detailDateKey === key ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.detailDateKey === key ? Color.White : AppColor.textSecondary)
                  .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                  .backgroundColor(this.detailDateKey === key ? AppColor.seed : AppColor.card)
                  .borderRadius(16)
                  .onClick(() => {
                    this.selectDetailDate(key);
                  })
              }, (key: string) => `${this.detailRevision}|d|${key}`)
            }
            .padding({ left: 2, right: 2 })
          }
          .layoutWeight(1)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)

          Text('日期')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.seed)
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .backgroundColor(AppColor.brandLight)
            .borderRadius(14)
            .onClick(() => {
              this.pickDetailDate();
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 4, bottom: 8 })

        Divider()
          .color(AppColor.divider)
          .strokeWidth(1)

        if (this.detailLoading && this.detailEvents.length === 0) {
          Column() {
            this.loadingBlock()
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12 })
        } else if (this.detailError.length > 0 && this.detailEvents.length === 0) {
          Column({ space: 12 }) {
            Text('占用时段加载失败')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
            Text(this.detailError)
              .fontSize(13)
              .fontColor(AppColor.error)
              .textAlign(TextAlign.Center)
              .lineHeight(19)
            Row({ space: 10 }) {
              Button('重新加载')
                .fontSize(14)
                .height(40)
                .backgroundColor(AppColor.seed)
                .onClick(() => {
                  this.startDetailLoad(true);
                })
              if (this.detailAuthError) {
                Button('重新登录')
                  .fontSize(14)
                  .height(40)
                  .backgroundColor(AppColor.brandLight)
                  .fontColor(AppColor.seed)
                  .onClick(() => {
                    this.goLogin(true);
                  })
              }
            }
          }
          .width('100%')
          .padding({ top: 40, bottom: 40, left: 24, right: 24 })
          .backgroundColor(AppColor.card)
          .borderRadius(20)
          .margin({ left: 14, right: 14, top: 12 })
        } else if (this.detailEvents.length === 0) {
          Column({ space: 10 }) {
            Stack() {
              Text('闲')
                .fontSize(22)
                .fontWeight(FontWeight.Medium)
                .fontColor('#2E7D32')
                .width(52)
                .height(52)
                .textAlign(TextAlign.Center)
                .backgroundColor('#E6F4EA')
                .borderRadius(16)
            }
            Text('当日全天无占用')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
            Text('该教室在这一天没有课程、考试或预约记录')
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .padding({ top: 46, bottom: 46, left: 20, right: 20 })
          .backgroundColor(AppColor.card)
          .borderRadius(20)
          .margin({ left: 14, right: 14, top: 12 })
        } else {
          if (this.detailError.length > 0) {
            Row() {
              Text(this.detailError)
                .fontSize(12)
                .fontColor(AppColor.error)
                .layoutWeight(1)
              Text('重试')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.seed)
                .padding({ left: 8 })
                .onClick(() => {
                  this.startDetailLoad(false);
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor('#FFEBEE')
            .borderRadius(12)
            .margin({ left: 14, right: 14, top: 8 })
          }
          List({ space: 10 }) {
            ForEach(this.detailEvents, (event: RoomOccupancyEvent, index: number) => {
              ListItem() {
                this.occupancyEventCard(event)
              }
            }, (event: RoomOccupancyEvent, index: number) =>
              `${this.detailRevision}|${index}|${event.id}|${event.startTime.getTime()}|${event.title}|${event.type}`)
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 14, right: 14, top: 12, bottom: 16 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppColor.bg)
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.headerBar()
        this.filterBar()
        this.contentArea()
      }
      .width('100%')
      .height('100%')

      this.detailPage()
      if (this.showAuthWeb) {
        Web({ src: this.authWebUrl, controller: this.authCtl })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .userAgent(AUTH_UA)
          .mixedMode(MixedMode.All)
          .width(1)
          .height(1)
          .opacity(0.01)
          .position({ x: 0, y: 0 })
          .onPageBegin((event) => {
            this.onAuthPageBegin(event.url);
          })
          .onPageEnd(() => {
            this.onAuthPageEnd();
          })
      }
      this.locationSheet()
      this.timeSheet()
      this.statusSheet()
      this.infoSheet()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}