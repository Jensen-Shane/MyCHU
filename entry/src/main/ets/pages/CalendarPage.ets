import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor, AppSize } from '../common/Theme';
import { Endpoints } from '../common/Endpoints';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  CalendarData,
  CalendarDateUtil,
  CalendarEvent,
  CalendarTerm,
  CalendarWeek
} from '../model/Calendar';
import { CalendarParser } from '../services/CalendarParser';
import { CalendarStore } from '../services/CalendarStore';
import { CourseReminderService } from '../services/CourseReminderService';
import {
  MobileCampusFetchResult,
  MobileCampusService,
  TokenExchangeResult
} from '../services/MobileCampusService';

const TAG: string = 'MyCHU';
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0.6778.200 Mobile Safari/537.36';
const WEEKDAY_NAMES: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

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

function formatClock(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  const d = new Date(ms);
  const mo = d.getMonth() + 1;
  const day = d.getDate();
  const hh = d.getHours() < 10 ? `0${d.getHours()}` : `${d.getHours()}`;
  const mm = d.getMinutes() < 10 ? `0${d.getMinutes()}` : `${d.getMinutes()}`;
  return `${mo}月${day}日 ${hh}:${mm}`;
}

function sortTermsNewestFirst(terms: CalendarTerm[]): CalendarTerm[] {
  const list = terms.slice();
  list.sort((a: CalendarTerm, b: CalendarTerm) => {
    if (a.academicYear !== b.academicYear) {
      return a.academicYear < b.academicYear ? 1 : -1;
    }
    return b.semester - a.semester;
  });
  return list;
}

@Component
struct CalendarWeekItem {
  @Prop week: CalendarWeek = new CalendarWeek();
  @Prop events: CalendarEvent[] = [];
  @Prop isCurrentWeek: boolean = false;
  @Prop todayKey: string = '';
  onDayTap: (dateKey: string) => void = (dateKey: string) => {};

  private dayKey(index: number): string {
    return CalendarDateUtil.addDays(this.week.startDate, index);
  }

  private dayEvents(key: string): CalendarEvent[] {
    const out: CalendarEvent[] = [];
    for (const e of this.events) {
      if (e.date === key) {
        out.push(e);
      }
    }
    return out;
  }

  private dayNumber(index: number): number {
    return CalendarDateUtil.dayOfMonth(this.dayKey(index));
  }

  private monthPrefix(index: number): string {
    const key = this.dayKey(index);
    const day = CalendarDateUtil.dayOfMonth(key);
    return day === 1 ? `${CalendarDateUtil.monthOf(key)}月` : '';
  }

  private isToday(index: number): boolean {
    return this.dayKey(index) === this.todayKey;
  }

  private hasExamWeek(): boolean {
    for (const e of this.events) {
      if (!e.isCommonHoliday && e.title.indexOf('考试周') >= 0) {
        return true;
      }
    }
    return false;
  }

  @Builder
  private dayCell(index: number) {
    Column() {
      if (this.monthPrefix(index).length > 0) {
        Text(this.monthPrefix(index))
          .fontSize(9)
          .fontColor(AppColor.textTertiary)
          .height(13)
      } else {
        Blank().height(13)
      }
      Text(`${this.dayNumber(index)}`)
        .fontSize(14)
        .fontWeight(this.isToday(index) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isToday(index) ? AppColor.seed :
          (index >= 5 ? AppColor.error : AppColor.text))
        .height(20)
        .textAlign(TextAlign.Center)
      Row({ space: 2 }) {
        ForEach(this.dayEvents(this.dayKey(index)).slice(0, 3), (ev: CalendarEvent, i: number) => {
          Circle({ width: 4, height: 4 })
            .fill(ev.isCommonHoliday ? AppColor.error : AppColor.seed)
        }, (ev: CalendarEvent, i: number) => `${ev.date}|${ev.title}|${i}`)
      }
      .height(6)
      .justifyContent(FlexAlign.Center)
    }
    .layoutWeight(1)
    .padding({ top: 4, bottom: 4 })
    .backgroundColor(this.isToday(index) ? AppColor.brandLight : Color.Transparent)
    .border({
      width: this.isToday(index) ? 1.5 : 0,
      color: this.isToday(index) ? AppColor.seed : Color.Transparent
    })
    .borderRadius(8)
    .onClick(() => {
      if (this.dayEvents(this.dayKey(index)).length > 0) {
        this.onDayTap(this.dayKey(index));
      }
    })
  }

  build() {
    Row({ space: 0 }) {
      Column({ space: 2 }) {
        Text(`第${this.week.week}周`)
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isCurrentWeek ? AppColor.seed : AppColor.text)
        if (this.week.isHoliday) {
          Text('（假期）')
            .fontSize(9)
            .fontColor(AppColor.textSecondary)
            .textAlign(TextAlign.Center)
        }
        if (this.hasExamWeek()) {
          Text('（考试周）')
            .fontSize(9)
            .fontColor(AppColor.textSecondary)
            .textAlign(TextAlign.Center)
        }
        if (this.week.event.length > 0) {
          Text(this.week.event)
            .fontSize(9)
            .fontColor(AppColor.textTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
        }
      }
      .width(76)
      .padding({ top: 5, right: 4 })

      ForEach([0, 1, 2, 3, 4, 5, 6], (idx: number) => {
        this.dayCell(idx)
      }, (idx: number) => `${idx}`)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 6, bottom: 6, left: 4, right: 4 })
    .backgroundColor(this.isCurrentWeek ? '#EDF4FF' : (this.week.isHoliday ? '#F1F2F5' : AppColor.card))
    .borderRadius(12)
    .margin({ top: 2, bottom: 2 })
  }
}

@Entry
@Component
struct CalendarPage {
  @StorageLink('isLoggedIn') @Watch('onLoginChanged') isLoggedIn: boolean = false;
  @State terms: CalendarTerm[] = [];
  @State data: CalendarData | null = null;
  @State selectedTermId: string = '';
  @State currentTermId: string = '';
  @State dataRevision: number = 0;
  @State todayKey: string = '';
  @State loading: boolean = false;
  @State refreshing: boolean = false;
  @State phaseText: string = '正在读取校历…';
  @State errorMessage: string = '';
  @State fetchedAt: number = 0;
  @State showAuthWeb: boolean = false;
  @State showTermPicker: boolean = false;
  @State showDaySheet: boolean = false;
  @State daySheetDate: string = '';
  @State daySheetEvents: CalendarEvent[] = [];
  private authCtl: webview.WebviewController = new webview.WebviewController();
  private listScroller: Scroller = new Scroller();
  private loadGen: number = 0;
  private authGen: number = -1;
  private authPolling: boolean = false;
  private authCodeHandled: boolean = false;
  private authStartedAt: number = 0;
  private pendingKind: string = 'current';
  private pendingTerm: CalendarTerm | null = null;
  private pendingForce: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.todayKey = CalendarDateUtil.todayKey();
    this.fetchedAt = CalendarStore.fetchedAt();
    this.terms = sortTermsNewestFirst(CalendarStore.loadTerms());
    const cached = CalendarStore.loadCurrent();
    if (cached !== null) {
      this.applyData(cached);
      this.currentTermId = cached.term.id();
    }
    if (this.isLoggedIn) {
      if (cached !== null) {
        this.startLoadCurrent(true, true);
      } else {
        this.startLoadCurrent(false, true);
      }
    } else if (cached === null) {
      this.errorMessage = '请先登录统一身份认证后再查看校历。';
    }
  }

  onLoginChanged(): void {
    if (this.isLoggedIn && this.data === null) {
      this.startLoadCurrent(false, true);
    }
  }

  private applyData(next: CalendarData): void {
    this.data = next;
    this.selectedTermId = next.term.id();
    this.dataRevision++;
  }

  private failLoad(gen: number, message: string): void {
    if (gen !== this.loadGen) {
      return;
    }
    this.loadGen++;
    this.loading = false;
    this.refreshing = false;
    this.showAuthWeb = false;
    this.authCodeHandled = false;
    this.errorMessage = message;
    hilog.info(0x0000, TAG, 'calendar fail: %{public}s', message);
  }

  /** 没有移动校园业务 token 时，用隐藏 Web 走统一身份移动授权拿 mobile_code。 */
  private async beginWebAuth(gen: number): Promise<void> {
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (gen !== this.loadGen) {
      return;
    }
    if (!ensure.ok) {
      this.authGuard.promptIfNeeded(ensure);
      this.failLoad(gen, ensure.message);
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
    hilog.info(0x0000, TAG, 'calendar auth web start gen=%{public}d', gen);
  }

  private async recoverMobileAuth(gen: number): Promise<void> {
    if (this.authGuard.isRunning() || gen !== this.loadGen) {
      return;
    }
    this.showAuthWeb = false;
    this.authCodeHandled = true;
    this.phaseText = '正在自动恢复统一身份认证…';
    const res = await this.authGuard.recover(() => {
      if (gen !== this.loadGen) {
        return;
      }
      this.startAuthWeb(gen);
    });
    if (!res.ok) {
      this.authGuard.promptIfNeeded(res);
      this.failLoad(gen, res.message);
    }
  }

  private onAuthPageEnd(): void {
    hilog.info(0x0000, TAG, 'calendar auth page end gen=%{public}d', this.authGen);
    const gen = this.authGen;
    if (gen !== this.loadGen || this.authCodeHandled) {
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
      while (Date.now() < deadline && gen === this.loadGen && !this.authCodeHandled) {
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
          hilog.info(0x0000, TAG, 'calendar auth url=%{public}s hasLogin=%{public}s',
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
      if (gen === this.loadGen && !this.authCodeHandled) {
        this.failLoad(gen, '移动校园授权超时，请稍后重试。');
      }
    } catch (e) {
      if (gen === this.loadGen && !this.authCodeHandled) {
        this.failLoad(gen, '移动校园授权失败，请稍后重试。');
      }
    } finally {
      this.authPolling = false;
    }
  }

  private async handleMobileCode(gen: number, code: string): Promise<void> {
    this.authGuard.markHealthy();
    this.showAuthWeb = false;
    this.phaseText = '正在完成移动校园登录…';
    hilog.info(0x0000, TAG, 'calendar got mobile_code len=%{public}d', code.length);
    const ex: TokenExchangeResult = await MobileCampusService.exchangeFromMobileCode(code);
    if (gen !== this.loadGen) {
      return;
    }
    if (!ex.ok) {
      this.failLoad(gen, ex.message);
      return;
    }
    this.phaseText = '正在读取校历…';
    if (this.pendingKind === 'term' && this.pendingTerm !== null) {
      await this.fetchTermWithToken(gen, ex.token, this.pendingTerm, false);
    } else {
      await this.fetchCurrentWithToken(gen, ex.token, false);
    }
  }

  /** 开始加载“当前学期”校历（同时刷新学期目录）。 */
  private startLoadCurrent(force: boolean, silentIfCached: boolean = false): void {
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再查看校历。';
      return;
    }
    const gen = ++this.loadGen;
    this.errorMessage = '';
    this.pendingKind = 'current';
    this.pendingTerm = null;
    this.pendingForce = force;
    this.showTermPicker = false;
    if (this.data === null) {
      this.loading = true;
    }
    if (!silentIfCached || force) {
      this.refreshing = true;
    }
    this.phaseText = '正在连接移动校园…';
    const token = MobileCampusService.token();
    if (token.length === 0) {
      this.loading = this.data === null;
      this.beginWebAuth(gen);
      return;
    }
    this.fetchCurrentWithToken(gen, token, true);
  }

  private async fetchCurrentWithToken(gen: number, token: string, allowReauth: boolean): Promise<void> {
    if (gen !== this.loadGen) {
      return;
    }
    this.phaseText = '正在读取校历…';
    const curRes = await MobileCampusService.fetchCurrentCalendar(token);
    if (gen !== this.loadGen) {
      return;
    }
    if (curRes.authError && allowReauth) {
      MobileCampusService.clearToken();
      this.loading = this.data === null;
      this.beginWebAuth(gen);
      return;
    }
    if (!curRes.ok || curRes.data === null) {
      this.failLoad(gen, curRes.message.length > 0 ? curRes.message : '校历暂时无法加载，请稍后重试。');
      return;
    }
    let parsed: CalendarData;
    try {
      parsed = CalendarParser.parseCalendar(curRes.data);
    } catch (e) {
      const msg = e instanceof Error ? (e as Error).message : '校历数据解析失败';
      this.failLoad(gen, msg);
      return;
    }
    CalendarStore.saveCurrent(parsed);
    CourseReminderService.refresh();
    this.currentTermId = parsed.term.id();
    this.fetchedAt = Date.now();
    this.applyData(parsed);
    hilog.info(0x0000, TAG, 'calendar current ok term=%{public}s weeks=%{public}d events=%{public}d',
      parsed.term.label(), parsed.weeks.length, parsed.events.length);

    // 学期目录：失败不影响校历正文展示
    const termRes = await MobileCampusService.fetchCalendarTerms(token);
    if (gen !== this.loadGen) {
      return;
    }
    if (termRes.ok && termRes.data !== null) {
      try {
        const fetchedTerms = CalendarParser.parseTerms(termRes.data);
        if (fetchedTerms.length > 0) {
          this.terms = sortTermsNewestFirst(fetchedTerms);
          CalendarStore.saveTerms(this.terms);
        }
      } catch (e) {
        hilog.info(0x0000, TAG, 'calendar terms parse fail');
      }
    } else if (termRes.authError && allowReauth) {
      // 正文已拿到，仅清除失效 token，下次刷新时再走授权
      MobileCampusService.clearToken();
    }
    this.loading = false;
    this.refreshing = false;
    this.errorMessage = '';
    this.scrollToCurrentWeek(parsed);
  }

  private selectTerm(term: CalendarTerm): void {
    this.showTermPicker = false;
    if (this.data !== null && this.data.term.id() === term.id() && this.selectedTermId === term.id()) {
      return;
    }
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再查看校历。';
      return;
    }
    const gen = ++this.loadGen;
    this.errorMessage = '';
    this.pendingKind = 'term';
    this.pendingTerm = term;
    this.pendingForce = false;
    const cached = CalendarStore.loadTermData(term.academicYear, term.semester);
    if (cached !== null) {
      this.applyData(cached);
      this.loading = false;
      this.scrollToCurrentWeek(cached);
    } else {
      this.loading = true;
    }
    this.refreshing = true;
    this.phaseText = '正在读取校历…';
    const token = MobileCampusService.token();
    if (token.length === 0) {
      this.beginWebAuth(gen);
      return;
    }
    this.fetchTermWithToken(gen, token, term, true);
  }

  private async fetchTermWithToken(gen: number, token: string, term: CalendarTerm, allowReauth: boolean): Promise<void> {
    if (gen !== this.loadGen) {
      return;
    }
    this.phaseText = '正在读取校历…';
    const res: MobileCampusFetchResult = await MobileCampusService.fetchHistoricalCalendar(
      token, term.academicYear, term.semester);
    if (gen !== this.loadGen) {
      return;
    }
    if (res.authError && allowReauth) {
      MobileCampusService.clearToken();
      this.beginWebAuth(gen);
      return;
    }
    if (!res.ok || res.data === null) {
      // 有缓存时保留缓存展示，只提示刷新失败
      if (this.data !== null && this.selectedTermId === term.id()) {
        this.loading = false;
        this.refreshing = false;
        this.errorMessage = res.message.length > 0 ? res.message : '校历刷新失败';
      } else {
        this.failLoad(gen, res.message.length > 0 ? res.message : '校历暂时无法加载，请稍后重试。');
      }
      return;
    }
    let parsed: CalendarData;
    try {
      parsed = CalendarParser.overlayTermDirectory(CalendarParser.parseCalendar(res.data), term);
    } catch (e) {
      const msg = e instanceof Error ? (e as Error).message : '校历数据解析失败';
      this.failLoad(gen, msg);
      return;
    }
    CalendarStore.saveTermData(parsed);
    this.applyData(parsed);
    this.loading = false;
    this.refreshing = false;
    this.errorMessage = '';
    hilog.info(0x0000, TAG, 'calendar term ok term=%{public}s weeks=%{public}d events=%{public}d',
      parsed.term.label(), parsed.weeks.length, parsed.events.length);
    this.scrollToCurrentWeek(parsed);
  }

  private scrollToCurrentWeek(data: CalendarData): void {
    setTimeout(() => {
      if (this.data === null) {
        return;
      }
      if (this.data.term.id() !== data.term.id()) {
        return;
      }
      const w = data.weekFor(this.todayKey);
      if (w === null) {
        // 历史学期或今天不在周次范围内时回到第一周
        try {
          this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
        } catch (e) {
          // ignore
        }
        return;
      }
      let index = -1;
      for (let i = 0; i < data.weeks.length; i++) {
        if (data.weeks[i].week === w.week && data.weeks[i].startDate === w.startDate) {
          index = i;
          break;
        }
      }
      if (index >= 0) {
        try {
          this.listScroller.scrollToIndex(index + 1, true, ScrollAlign.START);
        } catch (e) {
          // 列表尚未挂载时忽略
        }
      }
    }, 380);
  }

  private refresh(): void {
    if (this.loading || this.refreshing) {
      return;
    }
    this.startLoadCurrent(true);
  }

  private weekEvents(week: CalendarWeek): CalendarEvent[] {
    const d = this.data;
    const out: CalendarEvent[] = [];
    if (d === null) {
      return out;
    }
    for (const e of d.events) {
      if (week.contains(e.date)) {
        out.push(e);
      }
    }
    return out;
  }

  private isCurrentWeek(week: CalendarWeek): boolean {
    return week.contains(this.todayKey);
  }

  private openDay(dateKey: string): void {
    const d = this.data;
    if (d === null) {
      return;
    }
    const out: CalendarEvent[] = [];
    for (const e of d.events) {
      if (e.date === dateKey) {
        out.push(e);
      }
    }
    if (out.length === 0) {
      return;
    }
    this.daySheetDate = dateKey;
    this.daySheetEvents = out;
    this.showDaySheet = true;
  }

  private statusLine(): string {
    const d = this.data;
    if (d === null) {
      return '';
    }
    if (this.selectedTermId === this.currentTermId) {
      const w = d.weekFor(this.todayKey);
      const wd = CalendarDateUtil.weekdayOf(this.todayKey);
      if (w === null) {
        return '今天不在校历周次范围内';
      }
      if (w.isHoliday) {
        return `本周为第${w.week}周（假期）`;
      }
      return `今天是第${w.week}周 ${WEEKDAY_NAMES[wd - 1]}`;
    }
    if (d.term.description.length > 0) {
      return d.term.description;
    }
    return `${d.weeks.length} 个教学周 · ${d.events.length} 个校历事件`;
  }

  private weekdayLabel(dateKey: string): string {
    const wd = CalendarDateUtil.weekdayOf(dateKey);
    return WEEKDAY_NAMES[wd - 1];
  }

  @Builder
  private topBar() {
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
      Text('校历')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      if (this.data !== null && this.terms.length > 0) {
        Row({ space: 3 }) {
          Text(this.data.term.label())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.seed)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('▾')
            .fontSize(11)
            .fontColor(AppColor.seed)
        }
        .constraintSize({ maxWidth: 156 })
        .padding({ left: 10, right: 8, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(14)
        .onClick(() => {
          if (!this.loading && !this.refreshing) {
            this.showTermPicker = true;
          }
        })
      }
      Row({ space: 4 }) {
        if (this.refreshing) {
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
  private loadingBody() {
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
    .padding({ top: 80, left: 28, right: 28 })
  }

  @Builder
  private errorBody() {
    Column({ space: 12 }) {
      Text('历')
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
              this.startLoadCurrent(true);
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
    .padding({ top: 70, left: 30, right: 30 })
  }

  @Builder
  private summaryCard() {
    if (this.data !== null) {
      Row() {
        Column({ space: 4 }) {
          Text(this.selectedTermId === this.currentTermId ? '当前学期' : '历史学期')
            .fontSize(11)
            .fontColor(AppColor.textTertiary)
          Text(this.data.term.label())
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Text(this.statusLine())
            .fontSize(12)
            .fontColor(this.selectedTermId === this.currentTermId ? AppColor.seed : AppColor.textSecondary)
            .lineHeight(18)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(`${this.data.weeks.length}`)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.seed)
          Text('个教学周')
            .fontSize(10)
            .fontColor(AppColor.textTertiary)
        }
        .padding({ left: 10 })
      }
      .width('100%')
      .padding(16)
      .backgroundColor(AppColor.card)
      .borderRadius(AppSize.cardRadius)
    }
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
  private weekHeader() {
    Row() {
      Text('周次')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.textSecondary)
        .width(76)
        .textAlign(TextAlign.Center)
      ForEach([0, 1, 2, 3, 4, 5, 6], (idx: number) => {
        Text(['一', '二', '三', '四', '五', '六', '日'][idx])
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(idx >= 5 ? AppColor.error : AppColor.textSecondary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
      }, (idx: number) => `${idx}`)
    }
    .width('100%')
    .height(34)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 4, right: 4 })
    .backgroundColor(AppColor.surfaceVariant)
    .borderRadius(12)
    .margin({ top: 6, bottom: 4 })
  }

  @Builder
  private calendarList() {
    if (this.data !== null) {
      if (this.data.weeks.length === 0) {
        Column({ space: 8 }) {
          Text('该学期暂无周次数据')
            .fontSize(15)
            .fontColor(AppColor.textSecondary)
        }
        .width('100%')
        .padding({ top: 60 })
      } else {
        List({ scroller: this.listScroller, space: 0 }) {
          ListItem() {
            this.weekHeader()
          }
          ForEach(this.data.weeks, (week: CalendarWeek) => {
            ListItem() {
              CalendarWeekItem({
                week: week,
                events: this.weekEvents(week),
                isCurrentWeek: this.isCurrentWeek(week),
                todayKey: this.todayKey,
                onDayTap: (dateKey: string) => {
                  this.openDay(dateKey);
                }
              })
            }
          }, (week: CalendarWeek) => `${this.dataRevision}|${week.week}|${week.startDate}|${week.endDate}|${week.isHoliday}|${week.event}`)
          ListItem() {
            Column({ space: 4 }) {
              if (this.fetchedAt > 0) {
                Text(`更新于 ${formatClock(this.fetchedAt)}`)
                  .fontSize(10)
                  .fontColor(AppColor.textTertiary)
              }
              Text('点击带圆点的日期可查看当天校历事件 · 数据来自移动校园校历')
                .fontSize(10)
                .fontColor(AppColor.textTertiary)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding({ top: 10, bottom: 18 })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
  }

  @Builder
  private termPickerSheet() {
    Column({ space: 8 }) {
      Row() {
        Text('学期')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
        Blank()
        Text('刷新')
          .fontSize(13)
          .fontColor(AppColor.seed)
          .padding({ left: 10, right: 4, top: 4, bottom: 4 })
          .onClick(() => {
            this.showTermPicker = false;
            this.startLoadCurrent(true);
          })
        Text('关闭')
          .fontSize(13)
          .fontColor(AppColor.textSecondary)
          .padding({ left: 10, right: 4, top: 4, bottom: 4 })
          .onClick(() => {
            this.showTermPicker = false;
          })
      }
      .width('100%')
      .padding({ top: 4, bottom: 2 })

      Scroll() {
        Column({ space: 2 }) {
          ForEach(this.terms, (term: CalendarTerm) => {
            Row() {
              Text(term.label())
                .fontSize(15)
                .fontColor(term.id() === this.selectedTermId ? AppColor.seed : AppColor.text)
                .fontWeight(term.id() === this.selectedTermId ? FontWeight.Medium : FontWeight.Normal)
                .layoutWeight(1)
              if (term.id() === this.selectedTermId) {
                Text('✓')
                  .fontSize(16)
                  .fontColor(AppColor.seed)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .backgroundColor(term.id() === this.selectedTermId ? AppColor.brandLight : Color.Transparent)
            .borderRadius(12)
            .onClick(() => {
              this.selectTerm(term);
            })
          }, (term: CalendarTerm) => term.id())
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 390 })
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 22 })
    .backgroundColor(AppColor.card)
    .borderRadius({ topLeft: 24, topRight: 24 })
  }

  @Builder
  private daySheet() {
    Column({ space: 10 }) {
      Row() {
        Text(`${CalendarDateUtil.monthDay(this.daySheetDate)} · ${this.weekdayLabel(this.daySheetDate)}`)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
        Blank()
        Text('关闭')
          .fontSize(13)
          .fontColor(AppColor.textSecondary)
          .padding({ left: 12, top: 4, bottom: 4 })
          .onClick(() => {
            this.showDaySheet = false;
          })
      }
      .width('100%')

      Scroll() {
        Column({ space: 8 }) {
          ForEach(this.daySheetEvents, (ev: CalendarEvent, idx: number) => {
            Row({ space: 12 }) {
              Text(ev.isCommonHoliday ? '假' : '事')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(ev.isCommonHoliday ? AppColor.error : AppColor.seed)
                .width(34)
                .height(34)
                .textAlign(TextAlign.Center)
                .backgroundColor(ev.isCommonHoliday ? '#FFF1F0' : AppColor.brandLight)
                .borderRadius(11)
              Column({ space: 2 }) {
                Text(ev.isCommonHoliday ? '节假日' : '特殊事件')
                  .fontSize(11)
                  .fontColor(AppColor.textTertiary)
                Text(ev.title)
                  .fontSize(15)
                  .fontColor(AppColor.text)
                  .fontWeight(FontWeight.Medium)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding(10)
            .backgroundColor(AppColor.bg)
            .borderRadius(14)
          }, (ev: CalendarEvent, idx: number) => `${ev.date}|${ev.title}|${idx}`)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 360 })
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius({ topLeft: 24, topRight: 24 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        this.topBar()
        if (this.loading && this.data === null) {
          this.loadingBody()
        } else if (this.errorMessage.length > 0 && this.data === null) {
          this.errorBody()
        } else if (this.data === null) {
          Column({ space: 8 }) {
            Text('暂无校历数据')
              .fontSize(15)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .padding({ top: 80 })
        } else {
          Column({ space: 10 }) {
            this.summaryCard()
            if (this.errorMessage.length > 0) {
              this.errorBanner()
            }
            if (this.loading) {
              Row({ space: 8 }) {
                LoadingProgress()
                  .width(16)
                  .height(16)
                  .color(AppColor.seed)
                Text(this.phaseText)
                  .fontSize(12)
                  .fontColor(AppColor.textSecondary)
              }
              .width('100%')
              .padding({ left: 4 })
            }
            this.calendarList()
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppColor.bg)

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

      if (this.showTermPicker) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showTermPicker = false;
          })
        this.termPickerSheet()
      }

      if (this.showDaySheet) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showDaySheet = false;
          })
        this.daySheet()
      }
    }
    .width('100%')
    .height('100%')
  }
}