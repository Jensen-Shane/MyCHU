import { promptAction, router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { AppColor, AppSize } from '../common/Theme';
import { Endpoints } from '../common/Endpoints';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  NoticeColumn,
  NoticeDetail,
  NoticePageData,
  NoticeSearchGroup,
  PortalNotice
} from '../model/Notice';
import { NoticeParser } from '../services/NoticeParser';
import { NoticeStore } from '../services/NoticeStore';
import {
  MobileCampusFetchResult,
  MobileCampusService,
  TokenExchangeResult
} from '../services/MobileCampusService';

const TAG: string = 'MyCHU';
const PAGE_SIZE: number = 10;
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0.6778.200 Mobile Safari/537.36';

const LOCATION_SCRIPT: string = `(function () {
  try {
    var hasLogin = false;
    try {
      hasLogin = !!document.querySelector('#pwdLoginDiv, #username, input[name="username"], input[type="password"]');
    } catch (e) {}
    return JSON.stringify({
      href: String(location.href || ''),
      hash: String(location.hash || ''),
      title: String(document.title || ''),
      hasLogin: hasLogin
    });
  } catch (e) {
    return '';
  }
})()`;

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

function unwrapJsResult(raw: string): string | null {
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

function extractMobileCode(urlText: string): string {
  const m = /[#?&]mobile_code=([^&#]+)/.exec(urlText);
  if (m === null || m.length < 2) {
    return '';
  }
  try {
    return decodeURIComponent(m[1]).trim();
  } catch (e) {
    return m[1].trim();
  }
}

function escapeHtml(text: string): string {
  let out = text;
  out = out.replace(/&/g, '&amp;');
  out = out.replace(/</g, '&lt;');
  out = out.replace(/>/g, '&gt;');
  out = out.replace(/"/g, '&quot;');
  return out;
}

/** 对齐原版富文本渲染：忽略正文里的内联样式（字号/行高/字体/颜色），只保留结构标签。 */
function sanitizeNoticeHtml(raw: string): string {
  let out = raw;
  out = out.replace(/<style[^>]*>[\s\S]*?<\/style>/gi, '');
  out = out.replace(/<script[^>]*>[\s\S]*?<\/script>/gi, '');
  out = out.replace(/\s+style\s*=\s*"[^"]*"/gi, '');
  out = out.replace(/\s+style\s*=\s*'[^']*'/gi, '');
  out = out.replace(/<font[^>]*>/gi, '');
  out = out.replace(/<\/font>/gi, '');
  return out;
}

function buildDetailHtml(detail: NoticeDetail, fallbackTitle: string): string {
  const rawTitle = detail.title.trim().length > 0 ? detail.title.trim() : fallbackTitle.trim();
  const metaParts: string[] = [];
  if (detail.department.length > 0) {
    metaParts.push(escapeHtml(detail.department));
  }
  if (detail.publishedAt.length > 0) {
    metaParts.push(escapeHtml(detail.publishedAt));
  }
  const metaHtml = metaParts.length > 0 ? `<div class="meta">${metaParts.join(' · ')}</div>` : '';
  const content = detail.contentHtml.length > 0 ? sanitizeNoticeHtml(detail.contentHtml) : '<p class="empty">暂无正文</p>';
  return `<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<base href="https://app.chd.edu.cn/">
<style>
* { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
html, body { margin: 0; padding: 0; background: #ffffff; }
body {
  padding: 18px 16px 34px;
  font-family: -apple-system, BlinkMacSystemFont, "HarmonyOS Sans SC", "PingFang SC", "Microsoft YaHei", sans-serif;
  font-size: 15px;
  line-height: 1.75;
  color: #1A1C1E;
  word-break: break-word;
  overflow-wrap: anywhere;
}
h1.doc-title { font-size: 21px; line-height: 1.35; font-weight: 700; margin: 0 0 8px; color: #1A1C1E; }
.meta { font-size: 12px; color: #8A9099; margin: 0 0 18px; padding-bottom: 12px; border-bottom: 1px solid #E8EAED; }
.empty { color: #8A9099; text-align: center; padding: 28px 0; }
img { max-width: 100%; height: auto !important; border-radius: 8px; }
table { border-collapse: collapse; width: 100%; font-size: 14px; margin: 8px 0 12px; }
td, th { border: 1px solid #D8DCE2; padding: 6px 8px; vertical-align: top; }
a { color: #0A5CAD; word-break: break-all; }
.content p { margin: 0 0 10px; }
.content div { margin: 0; }
.content h1 { font-size: 21px; line-height: 1.4; font-weight: 700; margin: 10px 0 8px; }
.content h2 { font-size: 18px; line-height: 1.45; font-weight: 700; margin: 10px 0 8px; }
.content h3 { font-size: 16px; line-height: 1.5; font-weight: 700; margin: 8px 0 6px; }
.content b, .content strong { font-weight: 700; }
.content i, .content em { font-style: italic; }
.content u { text-decoration: underline; }
.content s, .content del { text-decoration: line-through; }
ul, ol { padding-left: 22px; margin: 0 0 10px; }
li { margin: 0 0 4px; }
blockquote { margin: 0 0 12px; padding: 8px 12px; border-left: 3px solid #0A5CAD; background: #F4F6FA; color: #5F6368; }
pre { white-space: pre-wrap; word-break: break-word; background: #F4F6FA; padding: 8px; border-radius: 6px; font-size: 13px; }
</style>
</head>
<body>
<h1 class="doc-title">${escapeHtml(rawTitle)}</h1>
${metaHtml}
<div class="content">${content}</div>
</body>
</html>`;
}

function formatClock(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  const d = new Date(ms);
  const hh = d.getHours() < 10 ? `0${d.getHours()}` : `${d.getHours()}`;
  const mm = d.getMinutes() < 10 ? `0${d.getMinutes()}` : `${d.getMinutes()}`;
  return `${hh}:${mm}`;
}

@Entry
@Component
struct NoticePage {
  @StorageLink('isLoggedIn') @Watch('onLoginChanged') isLoggedIn: boolean = false;
  @State notices: PortalNotice[] = [];
  @State columns: NoticeColumn[] = [];
  @State searchGroups: NoticeSearchGroup[] = [];
  @State activeTagId: string = '';
  @State activeTagName: string = '';
  @State query: string = '';
  @State searchText: string = '';
  @State noticesRevision: number = 0;
  @State pageNumber: number = 0;
  @State hasMore: boolean = false;
  @State loading: boolean = false;
  @State refreshing: boolean = false;
  @State loadingMore: boolean = false;
  @State loadMoreError: string = '';
  @State searchLoading: boolean = false;
  @State errorMessage: string = '';
  @State phaseText: string = '正在读取通知公告…';
  @State fetchedAt: number = 0;
  @State showAuthWeb: boolean = false;
  @State showColumnPicker: boolean = false;
  // 公告详情（覆盖在列表上方，关闭后保留列表滚动位置）
  @State showDetail: boolean = false;
  @State detail: NoticeDetail | null = null;
  @State detailLoading: boolean = false;
  @State detailError: string = '';
  @State detailFallbackTitle: string = '';
  @State detailNoticeId: string = '';
  @State detailTagId: string = '';
  @State detailWebReady: boolean = false;
  @State detailDataUrl: string = '';
  @State detailRevision: number = 0;
  private detailCtl: webview.WebviewController = new webview.WebviewController();
  private authCtl: webview.WebviewController = new webview.WebviewController();
  private opGen: number = 0;
  private searchSeq: number = 0;
  private columnsFetching: boolean = false;
  private authGen: number = -1;
  private authPolling: boolean = false;
  private authCodeHandled: boolean = false;
  private authStartedAt: number = 0;
  private pendingKind: string = 'list';
  private pendingOffset: number = 1;
  private pendingTagId: string = '';
  private pendingTheme: string = '';
  private pendingQuery: string = '';
  private pendingDetailId: string = '';
  private pendingDetailTagId: string = '';
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.fetchedAt = NoticeStore.fetchedAt();
    this.columns = NoticeStore.loadColumns();
    const cached = NoticeStore.loadFirstPage();
    if (cached.length > 0) {
      this.notices = cached;
      this.noticesRevision++;
      this.pageNumber = 1;
      this.hasMore = cached.length >= PAGE_SIZE;
    }
    if (this.isLoggedIn) {
      this.startLoadList(true);
    } else if (cached.length === 0) {
      this.errorMessage = '请先登录统一身份认证后再查看通知公告。';
    }
  }

  onBackPress(): boolean {
    if (this.showDetail) {
      this.closeDetail();
      return true;
    }
    if (this.showColumnPicker) {
      this.showColumnPicker = false;
      return true;
    }
    return false;
  }

  onLoginChanged(): void {
    if (!this.isLoggedIn) {
      return;
    }
    if (this.showDetail && this.detailError.length > 0) {
      this.startDetailLoad();
      return;
    }
    if (this.notices.length === 0 || this.errorMessage.length > 0) {
      this.startLoadList(true);
    }
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 1800 });
  }

  private isSearchMode(): boolean {
    return this.activeTagId.length === 0 && this.query.length > 0;
  }

  private isBrowseMode(): boolean {
    return this.activeTagId.length === 0 && this.query.length === 0;
  }

  private closeColumnText(): string {
    return this.activeTagId.length > 0 ? this.activeTagName : '全部栏目';
  }

  private activeChipText(): string {
    if (this.query.length > 0) {
      return `${this.activeTagName} · ${this.query}`;
    }
    return this.activeTagName;
  }

  // ---------------- 移动校园授权（复用校历同一授权链路） ----------------

  private async beginWebAuth(gen: number): Promise<void> {
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (gen !== this.opGen) {
      return;
    }
    if (!ensure.ok) {
      this.authGuard.promptIfNeeded(ensure);
      this.failOp(gen, ensure.message);
      return;
    }
    this.startAuthWeb(gen);
  }

  private startAuthWeb(gen: number): void {
    this.phaseText = '正在授权移动校园…';
    this.showAuthWeb = false;
    this.authCtl = new webview.WebviewController();
    this.authGen = gen;
    this.authPolling = false;
    this.authCodeHandled = false;
    this.authStartedAt = Date.now();
    this.showAuthWeb = true;
    hilog.info(0x0000, TAG, 'notice auth web start gen=%{public}d kind=%{public}s', gen, this.pendingKind);
  }

  private async recoverMobileAuth(gen: number): Promise<void> {
    if (this.authGuard.isRunning() || gen !== this.opGen) {
      return;
    }
    this.showAuthWeb = false;
    this.authCodeHandled = true;
    this.phaseText = '正在自动恢复统一身份认证…';
    const res = await this.authGuard.recover(() => {
      if (gen !== this.opGen) {
        return;
      }
      this.startAuthWeb(gen);
    });
    if (!res.ok) {
      this.authGuard.promptIfNeeded(res);
      this.failOp(gen, res.message);
    }
  }

  private onAuthPageEnd(): void {
    hilog.info(0x0000, TAG, 'notice auth page end gen=%{public}d', this.authGen);
    const gen = this.authGen;
    if (gen !== this.opGen || this.authCodeHandled) {
      return;
    }
    this.pollAuthLocation(gen);
  }

  private async pollAuthLocation(gen: number): Promise<void> {
    if (this.authPolling) {
      return;
    }
    this.authPolling = true;
    const deadline = Date.now() + 20000;
    let logged = 0;
    const script = LOCATION_SCRIPT;
    try {
      while (Date.now() < deadline && gen === this.opGen && !this.authCodeHandled) {
        let href = '';
        let hash = '';
        let hasLogin = false;
        try {
          const raw = await this.authCtl.runJavaScript(script);
          const text = unwrapJsResult(raw);
          if (text !== null && text.length > 0) {
            const obj = JSON.parse(text) as Record<string, Object>;
            href = obj['href'] === undefined || obj['href'] === null ? '' : `${obj['href'] as Object}`;
            hash = obj['hash'] === undefined || obj['hash'] === null ? '' : `${obj['hash'] as Object}`;
            hasLogin = obj['hasLogin'] === true;
          }
        } catch (e) {
          // 页面尚未就绪时继续轮询
        }
        if (logged < 6 && href.length > 0) {
          logged++;
          hilog.info(0x0000, TAG, 'notice auth url=%{public}s hasLogin=%{public}s',
            href.substring(0, Math.min(180, href.length)), `${hasLogin}`);
        }
        const full = `${href}${hash}`;
        const code = extractMobileCode(full);
        if (code.length > 0) {
          this.authCodeHandled = true;
          this.handleMobileCode(gen, code);
          return;
        }
        if (hasLogin && href.indexOf('ids.chd.edu.cn') >= 0 && href.indexOf('/authserver/login') >= 0 &&
          Date.now() - this.authStartedAt > 3500) {
          this.authCodeHandled = true;
          this.recoverMobileAuth(gen);
          return;
        }
        await sleep(450);
      }
      if (gen === this.opGen && !this.authCodeHandled) {
        this.failOp(gen, '移动校园授权超时，请稍后重试。');
      }
    } catch (e) {
      if (gen === this.opGen && !this.authCodeHandled) {
        this.failOp(gen, '移动校园授权失败，请稍后重试。');
      }
    } finally {
      this.authPolling = false;
    }
  }

  private async handleMobileCode(gen: number, code: string): Promise<void> {
    this.authGuard.markHealthy();
    this.showAuthWeb = false;
    this.phaseText = '正在完成移动校园登录…';
    hilog.info(0x0000, TAG, 'notice got mobile_code len=%{public}d', code.length);
    const ex: TokenExchangeResult = await MobileCampusService.exchangeFromMobileCode(code);
    if (gen !== this.opGen) {
      return;
    }
    if (!ex.ok) {
      this.failOp(gen, ex.message);
      return;
    }
    this.phaseText = '正在读取通知公告…';
    if (this.pendingKind === 'search') {
      await this.fetchSearchWithToken(gen, ex.token, this.pendingQuery, false);
    } else if (this.pendingKind === 'detail') {
      await this.fetchDetailWithToken(gen, ex.token, this.pendingDetailId, this.pendingDetailTagId, false);
    } else if (this.pendingKind === 'more') {
      await this.fetchPageWithToken(gen, ex.token, this.pendingOffset, this.pendingTagId, this.pendingTheme, false, false);
    } else {
      await this.fetchPageWithToken(gen, ex.token, 1, this.pendingTagId, this.pendingTheme, false, true);
    }
  }

  private failOp(gen: number, message: string): void {
    if (gen !== this.opGen) {
      return;
    }
    this.opGen++;
    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;
    this.searchLoading = false;
    this.showAuthWeb = false;
    this.authCodeHandled = true;
    if (this.pendingKind === 'detail') {
      this.detailLoading = false;
      this.detailError = message;
    } else {
      this.errorMessage = message;
    }
    hilog.info(0x0000, TAG, 'notice fail kind=%{public}s msg=%{public}s', this.pendingKind, message);
  }

  // ---------------- 列表加载 ----------------

  private resetListResult(): void {
    this.notices = [];
    this.noticesRevision++;
    this.pageNumber = 0;
    this.hasMore = true;
    this.errorMessage = '';
    this.loadMoreError = '';
    this.loadingMore = false;
  }

  private startLoadList(isRefresh: boolean): void {
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再查看通知公告。';
      return;
    }
    if (this.isSearchMode()) {
      this.loadSearchGroups();
      return;
    }
    const gen = ++this.opGen;
    this.searchSeq++;
    this.showColumnPicker = false;
    this.errorMessage = '';
    this.loadMoreError = '';
    this.pendingKind = 'list';
    this.pendingOffset = 1;
    this.pendingTagId = this.activeTagId;
    this.pendingTheme = this.query;
    const hasExisting = this.notices.length > 0;
    if (!hasExisting) {
      this.loading = true;
      this.refreshing = false;
    } else {
      this.loading = false;
      this.refreshing = isRefresh;
    }
    this.phaseText = '正在连接移动校园…';
    const token = MobileCampusService.token();
    if (token.length === 0) {
      this.beginWebAuth(gen);
      return;
    }
    this.fetchPageWithToken(gen, token, 1, this.activeTagId, this.query, true, true);
  }

  private async fetchPageWithToken(gen: number, token: string, offset: number, tagId: string,
    theme: string, allowReauth: boolean, replace: boolean): Promise<void> {
    const res: MobileCampusFetchResult =
      await MobileCampusService.fetchNoticeList(token, offset, tagId, theme);
    if (gen !== this.opGen) {
      return;
    }
    if (res.authError && allowReauth) {
      MobileCampusService.clearToken();
      this.pendingKind = replace ? 'list' : 'more';
      this.pendingOffset = offset;
      this.pendingTagId = tagId;
      this.pendingTheme = theme;
      this.beginWebAuth(gen);
      return;
    }
    if (!res.ok || res.data === null) {
      const msg = res.message.length > 0 ? res.message : '通知公告暂时无法加载，请稍后重试。';
      if (replace) {
        this.failOp(gen, msg);
      } else {
        this.loadingMore = false;
        this.loadMoreError = '加载失败，请重试';
      }
      return;
    }
    let page: NoticePageData;
    try {
      page = NoticeParser.parsePage(res.data, offset, PAGE_SIZE);
    } catch (e) {
      const msg = e instanceof Error ? (e as Error).message : '公告列表解析失败';
      if (replace) {
        this.failOp(gen, msg);
      } else {
        this.loadingMore = false;
        this.loadMoreError = '加载失败，请重试';
      }
      return;
    }
    if (replace) {
      this.notices = page.items;
      this.noticesRevision++;
      this.pageNumber = 1;
      this.hasMore = page.hasMore();
      this.loading = false;
      this.refreshing = false;
      this.errorMessage = '';
      if (this.isBrowseMode()) {
        if (page.items.length > 0) {
          NoticeStore.saveFirstPage(page.items);
          this.fetchedAt = Date.now();
          AppStorage.setOrCreate('noticeRevision', Date.now());
        }
      }
      this.loadColumnsWithToken(token);
    } else {
      const merged: PortalNotice[] = this.notices.slice();
      for (const item of page.items) {
        merged.push(item);
      }
      this.notices = merged;
      this.noticesRevision++;
      this.pageNumber = offset;
      this.hasMore = page.hasMore();
      this.loadingMore = false;
      this.loadMoreError = '';
    }
    hilog.info(0x0000, TAG, 'notice page ok offset=%{public}d count=%{public}d total=%{public}d more=%{public}s',
      offset, page.items.length, page.totalSize, `${page.hasMore()}`);
  }

  private loadMore(): void {
    if (this.loadingMore || this.loading || this.refreshing || !this.hasMore || this.isSearchMode()) {
      return;
    }
    if (!this.isLoggedIn) {
      this.loadMoreError = '请先登录后重试';
      return;
    }
    const offset = this.pageNumber + 1;
    const gen = ++this.opGen;
    this.loadingMore = true;
    this.loadMoreError = '';
    this.pendingKind = 'more';
    this.pendingOffset = offset;
    this.pendingTagId = this.activeTagId;
    this.pendingTheme = this.query;
    const token = MobileCampusService.token();
    if (token.length === 0) {
      this.beginWebAuth(gen);
      return;
    }
    this.fetchPageWithToken(gen, token, offset, this.activeTagId, this.query, true, false);
  }

  private async loadColumnsWithToken(token: string): Promise<void> {
    if (this.columnsFetching) {
      return;
    }
    this.columnsFetching = true;
    try {
      const res: MobileCampusFetchResult = await MobileCampusService.fetchNoticeColumns(token);
      if (res.ok && res.data !== null) {
        const cols = NoticeParser.parseColumns(res.data);
        if (cols.length > 0) {
          this.columns = cols;
          NoticeStore.saveColumns(cols);
        }
        hilog.info(0x0000, TAG, 'notice columns count=%{public}d', cols.length);
      }
    } catch (e) {
      hilog.info(0x0000, TAG, 'notice columns fail');
    } finally {
      this.columnsFetching = false;
    }
  }

  private refresh(): void {
    if (this.loading || this.refreshing || this.searchLoading) {
      return;
    }
    if (this.isSearchMode()) {
      this.loadSearchGroups();
      return;
    }
    if (this.notices.length === 0) {
      this.startLoadList(true);
    } else {
      this.startLoadList(true);
    }
  }

  // ---------------- 搜索 / 栏目筛选 ----------------

  private onSearchChanged(value: string): void {
    this.searchText = value;
    const q = value.trim();
    if (q === this.query) {
      return;
    }
    this.searchSeq++;
    this.opGen++;
    this.query = q;
    this.activeTagId = '';
    this.activeTagName = '';
    this.showColumnPicker = false;
    this.resetListResult();
    this.searchGroups = [];
    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;
    this.loadMoreError = '';
    this.errorMessage = '';
    if (q.length === 0) {
      this.searchLoading = false;
      this.startLoadList(true);
      return;
    }
    this.searchLoading = true;
    const seq = this.searchSeq;
    setTimeout(() => {
      if (seq === this.searchSeq) {
        this.loadSearchGroups();
      }
    }, 300);
  }

  private clearSearch(): void {
    this.searchText = '';
    this.onSearchChanged('');
  }

  private submitSearch(): void {
    this.searchSeq++;
    if (this.query.trim().length === 0) {
      return;
    }
    this.loadSearchGroups();
  }

  private async loadSearchGroups(): Promise<void> {
    const q = this.query.trim();
    if (!(this.activeTagId.length === 0 && q.length > 0)) {
      return;
    }
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再搜索公告。';
      return;
    }
    this.searchSeq++;
    const gen = ++this.opGen;
    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;
    this.loadMoreError = '';
    this.searchLoading = true;
    this.errorMessage = '';
    this.searchGroups = [];
    this.pendingKind = 'search';
    this.pendingQuery = q;
    const token = MobileCampusService.token();
    if (token.length === 0) {
      this.beginWebAuth(gen);
      return;
    }
    this.fetchSearchWithToken(gen, token, q, true);
  }

  private async fetchSearchWithToken(gen: number, token: string, q: string, allowReauth: boolean): Promise<void> {
    const res: MobileCampusFetchResult = await MobileCampusService.searchNoticeGroups(token, q);
    if (gen !== this.opGen) {
      return;
    }
    if (res.authError && allowReauth) {
      MobileCampusService.clearToken();
      this.pendingKind = 'search';
      this.pendingQuery = q;
      this.beginWebAuth(gen);
      return;
    }
    if (!res.ok || res.data === null) {
      this.failOp(gen, res.message.length > 0 ? res.message : '公告搜索失败，请稍后重试。');
      return;
    }
    let groups: NoticeSearchGroup[];
    try {
      groups = NoticeParser.parseSearchGroups(res.data);
    } catch (e) {
      this.failOp(gen, e instanceof Error ? (e as Error).message : '公告搜索解析失败');
      return;
    }
    this.searchGroups = groups;
    this.searchLoading = false;
    this.errorMessage = '';
    hilog.info(0x0000, TAG, 'notice search ok q=%{public}s groups=%{public}d', q, groups.length);
  }

  private openSearchGroup(group: NoticeSearchGroup): void {
    this.searchSeq++;
    this.activeTagId = group.tagId;
    this.activeTagName = group.tagName;
    this.resetListResult();
    this.searchLoading = false;
    this.startLoadList(true);
  }

  private backToSearchOrBrowse(): void {
    this.searchSeq++;
    this.activeTagId = '';
    this.activeTagName = '';
    this.resetListResult();
    this.loading = false;
    this.loadingMore = false;
    this.loadMoreError = '';
    this.searchLoading = false;
    if (this.isSearchMode()) {
      this.loadSearchGroups();
    } else {
      this.startLoadList(true);
    }
  }

  private selectColumn(column: NoticeColumn | null): void {
    this.showColumnPicker = false;
    const tagId = column === null ? '' : column.tagId;
    const tagName = column === null ? '' : column.tagName;
    if (tagId === this.activeTagId && tagName === this.activeTagName) {
      return;
    }
    this.activeTagId = tagId;
    this.activeTagName = tagName;
    this.resetListResult();
    this.searchLoading = false;
    this.startLoadList(true);
  }

  // ---------------- 公告详情 ----------------

  private openNotice(notice: PortalNotice): void {
    if (notice.id.length === 0) {
      this.toast('这条公告暂时无法查看，请稍后重试。');
      return;
    }
    this.detailNoticeId = notice.id;
    this.detailTagId = notice.tagId;
    this.detailFallbackTitle = notice.title;
    this.detail = null;
    this.detailError = '';
    this.detailLoading = true;
    this.detailWebReady = false;
    this.detailDataUrl = '';
    this.detailRevision++;
    this.detailCtl = new webview.WebviewController();
    this.showDetail = true;
    this.startDetailLoad();
  }

  private closeDetail(): void {
    if (this.detailLoading && this.pendingKind === 'detail') {
      this.opGen++;
      this.showAuthWeb = false;
      this.authCodeHandled = true;
      this.detailLoading = false;
    }
    this.showDetail = false;
    this.detailError = '';
  }

  private startDetailLoad(): void {
    if (!this.isLoggedIn) {
      this.detailLoading = false;
      this.detailError = '请先登录统一身份认证后再查看公告正文。';
      return;
    }
    const gen = ++this.opGen;
    this.pendingKind = 'detail';
    this.pendingDetailId = this.detailNoticeId;
    this.pendingDetailTagId = this.detailTagId;
    this.detailError = '';
    this.detailLoading = true;
    this.phaseText = '正在读取公告正文…';
    const token = MobileCampusService.token();
    if (token.length === 0) {
      this.beginWebAuth(gen);
      return;
    }
    this.fetchDetailWithToken(gen, token, this.detailNoticeId, this.detailTagId, true);
  }

  private async fetchDetailWithToken(gen: number, token: string, messageId: string, tagId: string,
    allowReauth: boolean): Promise<void> {
    const res: MobileCampusFetchResult = await MobileCampusService.fetchNoticeDetail(token, messageId, tagId);
    if (gen !== this.opGen) {
      return;
    }
    if (res.authError && allowReauth) {
      MobileCampusService.clearToken();
      this.pendingKind = 'detail';
      this.pendingDetailId = messageId;
      this.pendingDetailTagId = tagId;
      this.beginWebAuth(gen);
      return;
    }
    if (!res.ok || res.data === null) {
      this.failOp(gen, res.message.length > 0 ? res.message : '公告正文加载失败，请稍后重试。');
      return;
    }
    let d: NoticeDetail;
    try {
      d = NoticeParser.parseDetail(res.data);
    } catch (e) {
      this.failOp(gen, e instanceof Error ? (e as Error).message : '公告正文解析失败');
      return;
    }
    if (d.messageId.length === 0) {
      d.messageId = messageId;
    }
    if (d.tagId.length === 0) {
      d.tagId = tagId;
    }
    this.detail = d;
    this.detailLoading = false;
    this.detailError = '';
    this.detailRevision++;
    this.applyReadState(d.messageId, d.read);
    hilog.info(0x0000, TAG, 'notice detail ok id=%{public}s titleLen=%{public}d htmlLen=%{public}d read=%{public}s',
      d.messageId, d.title.length, d.contentHtml.length, `${d.read}`);
    this.renderDetailBody();
  }

  private applyReadState(messageId: string, read: boolean): void {
    const updated: PortalNotice[] = [];
    let changed = false;
    for (const n of this.notices) {
      if (n.id === messageId) {
        const copy = n.clone();
        if (copy.read !== read) {
          copy.read = read;
          changed = true;
        }
        updated.push(copy);
      } else {
        updated.push(n);
      }
    }
    if (changed) {
      this.notices = updated;
      this.noticesRevision++;
      AppStorage.setOrCreate('noticeRevision', Date.now());
    }
    NoticeStore.updateRead(messageId, read);
  }

  private renderDetailBody(): void {
    const d = this.detail;
    if (d === null || !this.showDetail) {
      return;
    }
    try {
      const html = buildDetailHtml(d, this.detailFallbackTitle);
      const bytes = new util.TextEncoder().encodeInto(html);
      const b64 = new util.Base64Helper().encodeToStringSync(bytes);
      this.detailDataUrl = `data:text/html;charset=utf-8;base64,${b64}`;
      hilog.info(0x0000, TAG, 'notice detail html ready id=%{public}s len=%{public}d', d.messageId, html.length);
    } catch (e) {
      hilog.info(0x0000, TAG, 'notice detail html err %{public}s', JSON.stringify(e));
    }
  }

  private openExternal(url: string): void {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      ctx.openLink(url).catch(() => {
        this.toast('无法打开链接');
      });
    } catch (e) {
      this.toast('无法打开链接');
    }
  }

  // ---------------- 界面 ----------------

  @Builder
  private listTopBar() {
    Row({ space: 8 }) {
      Text('‹')
        .fontSize(30)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width(32)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          router.back();
        })
      Text('通知公告')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Row({ space: 4 }) {
        if (this.refreshing || this.loading) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(AppColor.seed)
        }
        Text('刷新')
          .fontSize(13)
          .fontColor(this.loading || this.refreshing ? AppColor.textTertiary : AppColor.seed)
      }
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(AppColor.brandLight)
      .borderRadius(15)
      .onClick(() => {
        this.refresh();
      })
    }
    .width('100%')
    .padding({ left: 12, right: 16, top: 8, bottom: 6 })
  }

  @Builder
  private searchBar() {
    Row({ space: 8 }) {
      TextInput({ text: this.searchText, placeholder: '搜索公告标题或部门' })
        .fontSize(14)
        .placeholderFont({ size: 14 })
        .placeholderColor(AppColor.textTertiary)
        .height(42)
        .layoutWeight(1)
        .backgroundColor(AppColor.card)
        .borderRadius(14)
        .padding({ left: 14, right: 12 })
        .onChange((value: string) => {
          this.onSearchChanged(value);
        })
        .onSubmit(() => {
          this.submitSearch();
        })
      if (this.searchText.length > 0) {
        Text('✕')
          .fontSize(13)
          .fontColor(AppColor.textSecondary)
          .width(34)
          .height(34)
          .textAlign(TextAlign.Center)
          .backgroundColor(AppColor.surfaceVariant)
          .borderRadius(17)
          .onClick(() => {
            this.clearSearch();
          })
      }
    }
    .width('100%')
  }

  @Builder
  private columnFilter() {
    Row() {
      Row({ space: 6 }) {
        Text('栏目')
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
        Text(this.closeColumnText())
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 190 })
        Text('▾')
          .fontSize(12)
          .fontColor(AppColor.seed)
      }
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(AppColor.card)
      .borderRadius(16)
      .onClick(() => {
        if (!this.loading && !this.refreshing) {
          this.showColumnPicker = true;
        }
      })
      Blank()
      Text('下拉选择栏目筛选公告')
        .fontSize(11)
        .fontColor(AppColor.textTertiary)
    }
    .width('100%')
  }

  @Builder
  private fullLoadingBody() {
    Column({ space: 12 }) {
      LoadingProgress()
        .width(34)
        .height(34)
        .color(AppColor.seed)
      Text(this.phaseText)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
      Text('首次查看需要用统一身份认证静默授权移动校园，请稍候…')
        .fontSize(11)
        .fontColor(AppColor.textTertiary)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 70, left: 28, right: 28 })
  }

  @Builder
  private fullErrorBody() {
    Column({ space: 12 }) {
      Text('告')
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.seed)
        .width(64)
        .height(64)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.brandLight)
        .borderRadius(20)
      Text(this.errorMessage)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(21)
      Row({ space: 10 }) {
        if (this.isLoggedIn) {
          Button('重试')
            .fontSize(14)
            .height(38)
            .backgroundColor(AppColor.seed)
            .onClick(() => {
              this.errorMessage = '';
              if (this.isSearchMode()) {
                this.loadSearchGroups();
              } else {
                this.startLoadList(true);
              }
            })
        } else {
          Button('去登录')
            .fontSize(14)
            .height(38)
            .backgroundColor(AppColor.seed)
            .onClick(() => {
              router.pushUrl({ url: 'pages/LoginPage' });
            })
        }
      }
    }
    .width('100%')
    .padding({ top: 64, left: 30, right: 30 })
  }

  @Builder
  private errorBanner() {
    Row({ space: 8 }) {
      Text(this.errorMessage)
        .fontSize(12)
        .fontColor(AppColor.error)
        .layoutWeight(1)
        .lineHeight(17)
      Text('重试')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.seed)
        .onClick(() => {
          this.refresh();
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor('#FFF1F0')
    .borderRadius(12)
  }

  @Builder
  private emptyCard(text: string) {
    Column({ space: 10 }) {
      Text('空')
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.textTertiary)
        .width(52)
        .height(52)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(16)
      Text(text)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .padding({ top: 26, bottom: 26 })
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
  }

  @Builder
  private listPage() {
    Column() {
      this.listTopBar()
      if (this.loading && this.notices.length === 0 && !this.searchLoading && !this.isSearchMode()) {
        this.fullLoadingBody()
      } else if (this.errorMessage.length > 0 && this.notices.length === 0 && !this.searchLoading) {
        this.fullErrorBody()
      } else {
        // 搜索框与列表内容共用滚动区之外的上半部分，保证输入状态稳定
        Column({ space: 10 }) {
          this.searchBar()
          if (this.activeTagName.length > 0) {
            Row() {
              Row({ space: 6 }) {
                Text('筛选')
                  .fontSize(11)
                  .fontColor(AppColor.seed)
                  .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                  .backgroundColor(AppColor.brandLightStrong)
                  .borderRadius(7)
                Text(this.activeChipText())
                  .fontSize(13)
                  .fontColor(AppColor.seed)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 230 })
                Text('✕')
                  .fontSize(12)
                  .fontColor(AppColor.seed)
                  .padding({ left: 4, right: 4 })
              }
              .padding({ left: 8, right: 10, top: 6, bottom: 6 })
              .backgroundColor(AppColor.brandLight)
              .borderRadius(16)
              .onClick(() => {
                this.backToSearchOrBrowse();
              })
              Blank()
            }
            .width('100%')
          }
          if (this.isBrowseMode()) {
            this.columnFilter()
          }
          if (this.errorMessage.length > 0 && this.notices.length > 0) {
            this.errorBanner()
          }
          if (this.searchLoading) {
            Row({ space: 8 }) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(AppColor.seed)
              Text('正在搜索公告…')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
            }
            .width('100%')
            .padding({ left: 4 })
          }
        }
        .width('100%')
        .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding })

        if (this.isSearchMode()) {
          Scroll() {
            Column({ space: 8 }) {
              if (this.searchGroups.length > 0) {
                Column() {
                  ForEach(this.searchGroups, (group: NoticeSearchGroup, index: number) => {
                    Row({ space: 12 }) {
                      Text('栏')
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(AppColor.seed)
                        .width(34)
                        .height(34)
                        .textAlign(TextAlign.Center)
                        .backgroundColor(AppColor.brandLight)
                        .borderRadius(11)
                      Column({ space: 2 }) {
                        Text(group.tagName)
                          .fontSize(15)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(AppColor.text)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(group.latestTitle)
                          .fontSize(12)
                          .fontColor(AppColor.textSecondary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      Text(`${group.count} 条`)
                        .fontSize(11)
                        .fontColor(AppColor.textTertiary)
                      Text('›')
                        .fontSize(20)
                        .fontColor(AppColor.textTertiary)
                    }
                    .width('100%')
                    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
                    .onClick(() => {
                      this.openSearchGroup(group);
                    })

                    if (index !== this.searchGroups.length - 1) {
                      Divider()
                        .color(AppColor.divider)
                        .strokeWidth(1)
                        .margin({ left: 14, right: 14 })
                    }
                  }, (group: NoticeSearchGroup, index: number) =>
                    `${this.searchGroups.length}|${group.tagId}|${group.count}|${index}`)
                }
                .width('100%')
                .backgroundColor(AppColor.card)
                .borderRadius(AppSize.cardRadius)
              } else if (!this.searchLoading && this.errorMessage.length === 0) {
                this.emptyCard('没有找到匹配的公告')
              }
              Blank().height(24)
            }
            .width('100%')
            .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding, top: 10 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.TopStart)
        } else {
          Scroll() {
            Column({ space: 8 }) {
              Row() {
                Text(this.refreshing && this.notices.length > 0 ? '正在刷新…' : `已显示 ${this.notices.length} 条通知`)
                  .fontSize(12)
                  .fontColor(AppColor.textSecondary)
                Blank()
                if (this.hasMore && this.notices.length > 0) {
                  Text('还有更多')
                    .fontSize(11)
                    .fontColor(AppColor.textTertiary)
                }
              }
              .width('100%')
              .padding({ left: 4, right: 4, top: 2 })

              if (this.notices.length === 0 && !this.loading && this.errorMessage.length === 0) {
                this.emptyCard('没有符合条件的通知')
              } else if (this.notices.length > 0) {
                Column() {
                  ForEach(this.notices, (notice: PortalNotice, index: number) => {
                    Row({ space: 10 }) {
                      Text(notice.pinned ? '顶' : (notice.read ? '阅' : '告'))
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(notice.read ? AppColor.textTertiary : AppColor.seed)
                        .width(34)
                        .height(34)
                        .textAlign(TextAlign.Center)
                        .backgroundColor(notice.read ? AppColor.surfaceVariant : AppColor.brandLight)
                        .borderRadius(11)
                        .margin({ top: 2 })
                      Column({ space: 4 }) {
                        Text(notice.title)
                          .fontSize(15)
                          .fontWeight(notice.pinned ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(AppColor.text)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .lineHeight(21)
                        Row({ space: 6 }) {
                          if (notice.pinned) {
                            Text('置顶')
                              .fontSize(10)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(AppColor.seed)
                              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                              .backgroundColor(AppColor.brandLight)
                              .borderRadius(6)
                          }
                          Text(notice.column.length > 0 ? notice.column : notice.department)
                            .fontSize(11)
                            .fontColor(AppColor.textSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        }
                        .width('100%')
                        if (notice.publishedAt.length > 0) {
                          Text(notice.publishedAt)
                            .fontSize(10)
                            .fontColor(AppColor.textTertiary)
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      Text('›')
                        .fontSize(20)
                        .fontColor(AppColor.textTertiary)
                        .margin({ top: 6 })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)
                    .padding({ left: 14, right: 12, top: 13, bottom: 13 })
                    .onClick(() => {
                      this.openNotice(notice);
                    })

                    if (index !== this.notices.length - 1) {
                      Divider()
                        .color(AppColor.divider)
                        .strokeWidth(1)
                        .margin({ left: 14, right: 14 })
                    }
                  }, (notice: PortalNotice, index: number) =>
                    `${this.noticesRevision}|${notice.id}|${notice.read}|${notice.pinned}|${index}`)
                }
                .width('100%')
                .backgroundColor(AppColor.card)
                .borderRadius(AppSize.cardRadius)
              }

              if (this.notices.length > 0) {
                Column({ space: 6 }) {
                  if (this.loadingMore) {
                    Row({ space: 8 }) {
                      LoadingProgress()
                        .width(20)
                        .height(20)
                        .color(AppColor.seed)
                      Text('正在加载更多…')
                        .fontSize(12)
                        .fontColor(AppColor.textSecondary)
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                    .padding({ top: 10, bottom: 10 })
                  } else if (this.loadMoreError.length > 0) {
                    Text(this.loadMoreError)
                      .fontSize(12)
                      .fontColor(AppColor.error)
                    Text('重试')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(AppColor.seed)
                      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                      .backgroundColor(AppColor.brandLight)
                      .borderRadius(15)
                      .onClick(() => {
                        this.loadMore();
                      })
                  } else if (this.hasMore) {
                    Text('加载更多')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(AppColor.seed)
                      .padding({ left: 22, right: 22, top: 9, bottom: 9 })
                      .backgroundColor(AppColor.brandLight)
                      .borderRadius(18)
                      .onClick(() => {
                        this.loadMore();
                      })
                  } else {
                    Text('已全部加载')
                      .fontSize(12)
                      .fontColor(AppColor.textTertiary)
                  }
                }
                .width('100%')
                .padding({ top: 10, bottom: 6 })
              }

              if (this.fetchedAt > 0 && this.isBrowseMode()) {
                Text(`更新于 ${formatClock(this.fetchedAt)} · 数据来自移动校园通知公告`)
                  .fontSize(10)
                  .fontColor(AppColor.textTertiary)
                  .textAlign(TextAlign.Center)
                  .width('100%')
              }
              Blank().height(22)
            }
            .width('100%')
            .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding, top: 10 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.TopStart)
        }
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private detailTopBar() {
    Row({ space: 8 }) {
      Text('‹')
        .fontSize(30)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width(32)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.closeDetail();
        })
      Text('公告详情')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      if (!this.detailLoading && this.detailError.length === 0) {
        Text('刷新')
          .fontSize(13)
          .fontColor(AppColor.seed)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(AppColor.brandLight)
          .borderRadius(15)
          .onClick(() => {
            this.startDetailLoad();
          })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 16, top: 8, bottom: 6 })
  }

  @Builder
  private detailLoadingBody() {
    Column({ space: 12 }) {
      LoadingProgress()
        .width(34)
        .height(34)
        .color(AppColor.seed)
      Text(this.detailLoading ? '正在加载公告正文…' : this.phaseText)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .padding({ top: 90, left: 28, right: 28 })
  }

  @Builder
  private detailErrorBody() {
    Column({ space: 12 }) {
      Text('告')
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.seed)
        .width(64)
        .height(64)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.brandLight)
        .borderRadius(20)
      Text(this.detailError)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(21)
      Row({ space: 10 }) {
        if (this.isLoggedIn) {
          Button('重试')
            .fontSize(14)
            .height(38)
            .backgroundColor(AppColor.seed)
            .onClick(() => {
              this.startDetailLoad();
            })
        } else {
          Button('去登录')
            .fontSize(14)
            .height(38)
            .backgroundColor(AppColor.seed)
            .onClick(() => {
              router.pushUrl({ url: 'pages/LoginPage' });
            })
        }
      }
    }
    .width('100%')
    .padding({ top: 80, left: 30, right: 30 })
  }

  @Builder
  private detailPage() {
    Column() {
      this.detailTopBar()
      if (this.detailLoading && this.detail === null) {
        this.detailLoadingBody()
      } else if (this.detailError.length > 0 && this.detail === null) {
        this.detailErrorBody()
      } else if (this.detail !== null) {
        Column() {
          Web({
            src: this.detailDataUrl.length > 0 ? this.detailDataUrl : 'about:blank',
            controller: this.detailCtl
          })
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .mixedMode(MixedMode.All)
            .onControllerAttached(() => {
              this.detailWebReady = true;
            })
            .onPageEnd(() => {
              hilog.info(0x0000, TAG, 'notice detail web end rev=%{public}d', this.detailRevision);
            })
            .onLoadIntercept((event) => {
              const url = event.data.getRequestUrl();
              if (event.data.isMainFrame() && (url.indexOf('http://') === 0 || url.indexOf('https://') === 0)) {
                hilog.info(0x0000, TAG, 'notice detail intercept url=%{public}s',
                  url.substring(0, Math.min(180, url.length)));
                this.openExternal(url);
                return true;
              }
              return false;
            })
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ left: 12, right: 12, bottom: 12 })
        .borderRadius(18)
        .clip(true)
        .backgroundColor(AppColor.card)
      } else {
        Blank()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private columnPickerSheet() {
    Column({ space: 6 }) {
      Row() {
        Text('选择栏目')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
        Blank()
        Text('关闭')
          .fontSize(13)
          .fontColor(AppColor.textSecondary)
          .padding({ left: 10, right: 4, top: 4, bottom: 4 })
          .onClick(() => {
            this.showColumnPicker = false;
          })
      }
      .width('100%')
      .padding({ top: 4, bottom: 2 })

      Scroll() {
        Column({ space: 2 }) {
          Row() {
            Text('全部栏目')
              .fontSize(15)
              .fontColor(this.activeTagId.length === 0 ? AppColor.seed : AppColor.text)
              .fontWeight(this.activeTagId.length === 0 ? FontWeight.Medium : FontWeight.Normal)
              .layoutWeight(1)
            if (this.activeTagId.length === 0) {
              Text('✓')
                .fontSize(16)
                .fontColor(AppColor.seed)
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 13, bottom: 13 })
          .backgroundColor(this.activeTagId.length === 0 ? AppColor.brandLight : Color.Transparent)
          .borderRadius(12)
          .onClick(() => {
            this.selectColumn(null);
          })

          ForEach(this.columns, (column: NoticeColumn) => {
            Row() {
              Text(column.tagName)
                .fontSize(15)
                .fontColor(column.tagId === this.activeTagId ? AppColor.seed : AppColor.text)
                .fontWeight(column.tagId === this.activeTagId ? FontWeight.Medium : FontWeight.Normal)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (column.tagId === this.activeTagId) {
                Text('✓')
                  .fontSize(16)
                  .fontColor(AppColor.seed)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .backgroundColor(column.tagId === this.activeTagId ? AppColor.brandLight : Color.Transparent)
            .borderRadius(12)
            .onClick(() => {
              this.selectColumn(column);
            })
          }, (column: NoticeColumn) => `${this.activeTagId}|${column.tagId}`)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 400 })
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 22 })
    .backgroundColor(AppColor.card)
    .borderRadius({ topLeft: 24, topRight: 24 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      this.listPage()

      if (this.showDetail) {
        this.detailPage()
      }

      if (this.showAuthWeb) {
        Web({ src: Endpoints.idsMobileCallbackLogin, controller: this.authCtl })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .userAgent(MOBILE_UA)
          .mixedMode(MixedMode.All)
          .width(1)
          .height(1)
          .opacity(0.01)
          .position({ x: 0, y: 0 })
          .onPageEnd(() => {
            this.onAuthPageEnd();
          })
      }

      if (this.showColumnPicker) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showColumnPicker = false;
          })
        this.columnPickerSheet()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}
