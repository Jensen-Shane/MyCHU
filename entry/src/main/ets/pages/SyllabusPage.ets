import { promptAction, router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { Endpoints } from '../common/Endpoints';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  SyllabusCourseRow,
  SyllabusPageData,
  SyllabusScheduleEntry,
  SyllabusSearchFilters,
  SyllabusSemesterOption,
  sortSemestersNewestFirst
} from '../model/Syllabus';
import {
  buildSemesterQueryScript,
  buildSyllabusSearchScript,
  parseSemesterCalendar,
  parseSyllabusOverviewPayload,
  parseSyllabusSearchPayload,
  parseSyllabusTextPayload,
  SYLLABUS_OVERVIEW_SCRIPT,
  SyllabusOverviewPayload
} from '../services/SyllabusService';

const TAG: string = 'MyCHU';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';
const AUTO_LOAD_PAGES: number = 3;

function sleepMs(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

class SyllabusRunResult {
  ok: boolean = false;
  auth: boolean = false;
  message: string = '';
  page: SyllabusPageData = new SyllabusPageData();
  textHead: string = '';
}

interface MapLinkParams {
  fromMapLink: boolean;
  focusText: string;
}

@Component
struct SyllabusCourseCard {
  @Prop row: SyllabusCourseRow = new SyllabusCourseRow();
  @State expanded: boolean = false;

  private mapButton(location: string) {
    const params: MapLinkParams = { fromMapLink: true, focusText: location };
    router.pushUrl({ url: 'pages/CampusMapPage', params: params });
  }

  build() {
    Column() {
      Row() {
        Stack() {
          Text('课')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.seed)
        }
        .width(40)
        .height(40)
        .backgroundColor(AppColor.brandLight)
        .borderRadius(12)

        Column({ space: 3 }) {
          Text(this.row.title())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.row.sequenceLine().length > 0) {
            Text(this.row.sequenceLine())
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          if (this.row.subtitleLine().length > 0) {
            Text(this.row.subtitleLine())
              .fontSize(12.5)
              .fontColor(AppColor.textSecondary)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          if (this.row.metaLine().length > 0) {
            Text(this.row.metaLine())
              .fontSize(11.5)
              .fontColor(AppColor.textTertiary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 12 })

        Text(this.expanded ? '⌃' : '⌄')
          .fontSize(16)
          .fontColor(AppColor.textTertiary)
          .padding({ left: 8, top: 4, bottom: 4 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .onClick(() => {
        this.expanded = !this.expanded;
      })

      if (this.expanded) {
        Divider()
          .strokeWidth(1)
          .color(AppColor.divider)
          .margin({ top: 12, bottom: 4 })
        if (this.row.scheduleEntries.length === 0) {
          Text('暂无排课安排')
            .fontSize(13)
            .fontColor(AppColor.textTertiary)
            .width('100%')
            .padding({ left: 4, top: 10, bottom: 10 })
        } else {
          ForEach(this.row.scheduleEntries, (entry: SyllabusScheduleEntry, index: number) => {
            Row() {
              Text(entry.weekdayLabel)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(entry.weekdayLabel.length > 0 ? AppColor.seed : AppColor.textTertiary)
                .width(56)
              Column({ space: 2 }) {
                Text(entry.detailText().length > 0 ? entry.detailText() : entry.rawText)
                  .fontSize(13.5)
                  .fontColor(AppColor.text)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                if (entry.detailText().length > 0 && entry.location.length > 0) {
                  Text(entry.location)
                    .fontSize(12)
                    .fontColor(AppColor.textTertiary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (entry.location.length > 0) {
                Text('地图')
                  .fontSize(11)
                  .fontColor(AppColor.seed)
                  .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                  .backgroundColor(AppColor.brandLight)
                  .borderRadius(9)
                  .margin({ left: 8 })
                  .onClick(() => {
                    this.mapButton(entry.location);
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ top: 8, bottom: 8 })
          }, (entry: SyllabusScheduleEntry, index: number) => `${entry.rawText}|${entry.weekdayLabel}|${entry.periodText}|${index}`)
        }
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }
}

@Entry
@Component
struct SyllabusPage {
  @StorageLink('isLoggedIn') isLoggedIn: boolean = false;
  @State semesters: SyllabusSemesterOption[] = [];
  @State selectedSemesterId: string = '';
  @State rows: SyllabusCourseRow[] = [];
  @State total: number = 0;
  @State pageNo: number = 0;
  @State hasMore: boolean = false;
  @State loading: boolean = true;
  @State loadingMore: boolean = false;
  @State errorMessage: string = '';
  @State loadMoreError: string = '';
  @State pickerOpen: boolean = false;
  @State filterOpen: boolean = false;
  @State filterCount: number = 0;
  @State draftLessonNo: string = '';
  @State draftCourseName: string = '';
  @State draftCourseCode: string = '';
  @State draftCourseType: string = '';
  @State draftTeachClass: string = '';
  @State draftTeacher: string = '';
  @State showWeb: boolean = false;

  private ctl: webview.WebviewController = new webview.WebviewController();
  private webUrl: string = '';
  private requestGen: number = 0;
  private webGen: number = 0;
  private drivenWebGen: number = -1;
  private phase: string = '';
  private autoLoadedPages: number = 1;
  private filters: SyllabusSearchFilters = new SyllabusSearchFilters();
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.startInitialLoad();
  }

  aboutToDisappear(): void {
    this.requestGen++;
    this.webGen++;
    this.showWeb = false;
  }

  private startInitialLoad(): void {
    this.beginInitialLoad();
  }

  private async beginInitialLoad(): Promise<void> {
    if (!this.isLoggedIn) {
      this.loading = false;
      this.showWeb = false;
      this.errorMessage = '请先登录统一身份认证后再查询全校排课。';
      return;
    }
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.showWeb = false;
      this.errorMessage = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    this.requestGen++;
    this.webGen++;
    this.loading = true;
    this.loadingMore = false;
    this.errorMessage = '';
    this.loadMoreError = '';
    this.rows = [];
    this.semesters = [];
    this.selectedSemesterId = '';
    this.total = 0;
    this.pageNo = 0;
    this.hasMore = false;
    this.autoLoadedPages = 1;
    this.pickerOpen = false;
    this.phase = 'overview';
    this.drivenWebGen = -1;
    this.webUrl = `${Endpoints.academicSyllabus}?_=${Date.now()}`;
    if (this.showWeb) {
      try {
        this.ctl.loadUrl(this.webUrl);
        hilog.info(0x0000, TAG, 'syllabus refresh reload webGen=%{public}d', this.webGen);
        return;
      } catch (e) {
        hilog.info(0x0000, TAG, 'syllabus refresh loadUrl err %{public}s', JSON.stringify(e));
      }
    }
    this.ctl = new webview.WebviewController();
    this.showWeb = true;
    hilog.info(0x0000, TAG, 'syllabus start webGen=%{public}d', this.webGen);
  }

  private failInitial(webGen: number, message: string): void {
    if (webGen !== this.webGen) {
      return;
    }
    this.requestGen++;
    this.loading = false;
    this.loadingMore = false;
    this.showWeb = false;
    this.errorMessage = message;
    hilog.info(0x0000, TAG, 'syllabus initial fail: %{public}s', message);
  }

  private async evalJs(script: string): Promise<string> {
    try {
      return await this.ctl.runJavaScript(script);
    } catch (e) {
      return '';
    }
  }

  private async recoverWebAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    const res = await this.authGuard.recover(() => {
      this.drivenWebGen = -1;
      this.phase = 'overview';
      this.requestGen++;
      this.webGen++;
      this.errorMessage = '';
      this.loadMoreError = '';
      this.loading = true;
      this.loadingMore = false;
      this.webUrl = `${Endpoints.academicSyllabus}?_=${Date.now()}`;
      if (this.showWeb) {
        try {
          this.ctl.loadUrl(this.webUrl);
          return;
        } catch (e) {
          // 控制器失效时重建隐藏 WebView
        }
      }
      this.ctl = new webview.WebviewController();
      this.showWeb = true;
    });
    if (!res.ok) {
      this.failInitial(this.webGen, res.message);
      this.authGuard.promptIfNeeded(res);
    }
  }

  private onWebPageEnd(url: string): void {
    hilog.info(0x0000, TAG, 'syllabus web end url=%{public}s phase=%{public}s', url, this.phase);
    if (AuthService.isLoginRedirectUrl(url)) {
      this.recoverWebAuth();
      return;
    }
    if (url.indexOf('bkjw.chd.edu.cn') < 0) {
      return;
    }
    this.authGuard.markHealthy();
    if (this.drivenWebGen === this.webGen) {
      return;
    }
    this.drivenWebGen = this.webGen;
    this.driveInitial(this.webGen);
  }

  private async driveInitial(webGen: number): Promise<void> {
    const gen = this.requestGen;
    const deadline = Date.now() + 15000;
    let last: SyllabusOverviewPayload | null = null;
    let lastDiag = '';
    try {
      while (Date.now() < deadline && webGen === this.webGen) {
        const raw = await this.evalJs(SYLLABUS_OVERVIEW_SCRIPT);
        const p = parseSyllabusOverviewPayload(raw);
        if (p !== null) {
          last = p;
          lastDiag = `title=${p.title} url=${p.url} ready=${p.ready} tag=${p.tagId} def=${p.defaultId}`;
          if (AuthService.isLoginRedirectUrl(p.url)) {
            this.recoverWebAuth();
            return;
          }
          if (p.ready === 'complete' && p.tagId.length > 0) {
            break;
          }
          if (p.ready === 'complete' && p.tagId.length === 0 && p.url.indexOf('bkjw.chd.edu.cn') >= 0) {
            await sleepMs(400);
            const raw2 = await this.evalJs(SYLLABUS_OVERVIEW_SCRIPT);
            const p2 = parseSyllabusOverviewPayload(raw2);
            if (p2 !== null && AuthService.isLoginRedirectUrl(p2.url)) {
              this.recoverWebAuth();
              return;
            }
            if (p2 !== null && p2.tagId.length > 0) {
              last = p2;
              break;
            }
            hilog.info(0x0000, TAG, 'syllabus no tagId diag %{public}s head=%{public}s', lastDiag, p.textHead);
            this.failInitial(webGen, '未找到教务学期参数');
            return;
          }
        }
        await sleepMs(300);
      }
      if (webGen !== this.webGen || gen !== this.requestGen) {
        return;
      }
      if (last === null || last.tagId.length === 0) {
        hilog.info(0x0000, TAG, 'syllabus overview timeout diag %{public}s', lastDiag);
        this.failInitial(webGen, last !== null && last.ready === 'complete' ?
          '未找到教务学期参数' : '排课查询页加载超时，请稍后重试。');
        return;
      }
      hilog.info(0x0000, TAG, 'syllabus overview diag %{public}s', lastDiag);
      hilog.info(0x0000, TAG, 'syllabus overview head=%{public}s', last.textHead);

      const semRaw = await this.evalJs(buildSemesterQueryScript(last.tagId, last.defaultId));
      if (webGen !== this.webGen || gen !== this.requestGen) {
        return;
      }
      const sem = parseSyllabusTextPayload(semRaw);
      if (sem === null) {
        this.failInitial(webGen, '教务服务返回了无法识别的数据');
        return;
      }
      if (sem.error.length > 0) {
        this.failInitial(webGen, `排课查询失败：${sem.error}`);
        return;
      }
      if (sem.auth) {
        this.recoverWebAuth();
        return;
      }
      if (sem.status !== 200) {
        this.failInitial(webGen, `教务服务返回 HTTP ${sem.status}`);
        return;
      }
      const options = sortSemestersNewestFirst(parseSemesterCalendar(sem.text, last.defaultId));
      if (options.length === 0) {
        hilog.info(0x0000, TAG, 'syllabus semesters empty status=%{public}d head=%{public}s',
          sem.status, sem.textHead);
        this.failInitial(webGen, '未找到教务学期数据');
        return;
      }
      this.semesters = options;
      this.selectedSemesterId = options[0].id;
      hilog.info(0x0000, TAG, 'syllabus semesters count=%{public}d selected=%{public}s label=%{public}s',
        options.length, options[0].id, options[0].label);

      const searchFilters = this.filters.copy();
      const res = await this.runSearch(this.selectedSemesterId, searchFilters, 1);
      if (webGen !== this.webGen || gen !== this.requestGen) {
        return;
      }
      this.loading = false;
      if (!res.ok) {
        this.errorMessage = res.message;
        hilog.info(0x0000, TAG, 'syllabus first search fail: %{public}s head=%{public}s',
          res.message, res.textHead);
        return;
      }
      this.rows = res.page.rows;
      this.total = res.page.total;
      this.pageNo = res.page.pageNo > 0 ? res.page.pageNo : 1;
      this.hasMore = res.page.hasMore;
      this.autoLoadedPages = 1;
      this.errorMessage = '';
      hilog.info(0x0000, TAG, 'syllabus page ok page=%{public}d rows=%{public}d total=%{public}d hasMore=%{public}s',
        this.pageNo, this.rows.length, this.total, `${this.hasMore}`);
      if (this.hasMore) {
        this.autoLoadMore(gen, this.selectedSemesterId, searchFilters);
      }
    } catch (e) {
      this.failInitial(webGen, `排课查询异常：${e}`);
    }
  }

  private async runSearch(
    semesterId: string,
    filters: SyllabusSearchFilters,
    pageNo: number
  ): Promise<SyllabusRunResult> {
    const res = new SyllabusRunResult();
    const raw = await this.evalJs(buildSyllabusSearchScript(semesterId, filters, pageNo));
    const p = parseSyllabusSearchPayload(raw);
    if (p === null) {
      res.message = '排课查询超时或返回了无法识别的数据';
      return res;
    }
    if (p.error.length > 0) {
      res.message = `排课查询失败：${p.error}`;
      return res;
    }
    if (p.auth) {
      res.auth = true;
      res.message = AUTH_EXPIRED_MSG;
      return res;
    }
    if (p.status !== 200) {
      res.message = `教务服务返回 HTTP ${p.status}`;
      return res;
    }
    if (p.errorCode === 'no_table') {
      res.message = '未找到排课查询结果';
      res.textHead = p.textHead;
      return res;
    }
    res.ok = true;
    res.page = p.page;
    res.textHead = p.textHead;
    return res;
  }

  private async searchFirstPage(filters: SyllabusSearchFilters): Promise<void> {
    if (!this.showWeb || this.selectedSemesterId.length === 0) {
      this.startInitialLoad();
      return;
    }
    const gen = ++this.requestGen;
    const semesterId = this.selectedSemesterId;
    this.loading = true;
    this.loadingMore = false;
    this.errorMessage = '';
    this.loadMoreError = '';
    this.rows = [];
    this.total = 0;
    this.pageNo = 0;
    this.hasMore = false;
    this.autoLoadedPages = 1;
    const res = await this.runSearch(semesterId, filters, 1);
    if (gen !== this.requestGen) {
      return;
    }
    this.loading = false;
    if (!res.ok) {
      this.errorMessage = res.message;
      hilog.info(0x0000, TAG, 'syllabus search fail: %{public}s head=%{public}s', res.message, res.textHead);
      return;
    }
    this.rows = res.page.rows;
    this.total = res.page.total;
    this.pageNo = res.page.pageNo > 0 ? res.page.pageNo : 1;
    this.hasMore = res.page.hasMore;
    this.errorMessage = '';
    hilog.info(0x0000, TAG, 'syllabus search ok semester=%{public}s page=%{public}d rows=%{public}d total=%{public}d hasMore=%{public}s',
      semesterId, this.pageNo, this.rows.length, this.total, `${this.hasMore}`);
    if (this.hasMore) {
      this.autoLoadMore(gen, semesterId, filters);
    }
  }

  private async autoLoadMore(gen: number, semesterId: string, filters: SyllabusSearchFilters): Promise<void> {
    while (gen === this.requestGen && this.autoLoadedPages < AUTO_LOAD_PAGES && this.hasMore) {
      const nextPage = this.pageNo + 1;
      this.loadingMore = true;
      this.loadMoreError = '';
      const res = await this.runSearch(semesterId, filters, nextPage);
      if (gen !== this.requestGen) {
        return;
      }
      if (!res.ok) {
        this.loadingMore = false;
        this.loadMoreError = res.message;
        hilog.info(0x0000, TAG, 'syllabus auto load fail page=%{public}d: %{public}s', nextPage, res.message);
        return;
      }
      this.rows = this.rows.concat(res.page.rows);
      this.pageNo = res.page.pageNo > 0 ? res.page.pageNo : nextPage;
      this.hasMore = res.page.hasMore;
      this.total = res.page.total;
      this.autoLoadedPages++;
      this.loadingMore = false;
      hilog.info(0x0000, TAG, 'syllabus auto page ok page=%{public}d rows=%{public}d total=%{public}d',
        this.pageNo, this.rows.length, this.total);
    }
    this.loadingMore = false;
  }

  private async loadMoreManual(): Promise<void> {
    if (this.loading || this.loadingMore || !this.hasMore || !this.showWeb || this.selectedSemesterId.length === 0) {
      return;
    }
    const gen = this.requestGen;
    const semesterId = this.selectedSemesterId;
    const filters = this.filters.copy();
    const nextPage = this.pageNo + 1;
    this.loadingMore = true;
    this.loadMoreError = '';
    const res = await this.runSearch(semesterId, filters, nextPage);
    if (gen !== this.requestGen) {
      return;
    }
    this.loadingMore = false;
    if (!res.ok) {
      this.loadMoreError = res.message;
      hilog.info(0x0000, TAG, 'syllabus load more fail page=%{public}d: %{public}s', nextPage, res.message);
      return;
    }
    this.rows = this.rows.concat(res.page.rows);
    this.pageNo = res.page.pageNo > 0 ? res.page.pageNo : nextPage;
    this.hasMore = res.page.hasMore;
    this.total = res.page.total;
    hilog.info(0x0000, TAG, 'syllabus load more ok page=%{public}d rows=%{public}d total=%{public}d',
      this.pageNo, this.rows.length, this.total);
  }

  private selectedSemesterLabel(): string {
    for (const s of this.semesters) {
      if (s.id === this.selectedSemesterId) {
        return s.label.length > 0 ? s.label : s.id;
      }
    }
    if (this.selectedSemesterId.length > 0) {
      return this.selectedSemesterId;
    }
    return this.loading ? '加载中…' : '暂未获取学期';
  }

  private openFilterSheet(): void {
    this.draftLessonNo = this.filters.lessonNo;
    this.draftCourseName = this.filters.courseName;
    this.draftCourseCode = this.filters.courseCode;
    this.draftCourseType = this.filters.courseTypeName;
    this.draftTeachClass = this.filters.teachClassName;
    this.draftTeacher = this.filters.teacherName;
    this.filterOpen = true;
  }

  private submitFilters(): void {
    const f = new SyllabusSearchFilters();
    f.lessonNo = this.draftLessonNo.trim();
    f.courseCode = this.draftCourseCode.trim();
    f.courseName = this.draftCourseName.trim();
    f.courseTypeName = this.draftCourseType.trim();
    f.teachClassName = this.draftTeachClass.trim();
    f.teacherName = this.draftTeacher.trim();
    this.filters = f;
    this.filterCount = f.activeCount();
    this.filterOpen = false;
    if (this.selectedSemesterId.length === 0 || !this.showWeb) {
      this.startInitialLoad();
      return;
    }
    this.searchFirstPage(f.copy());
  }

  private chooseSemester(id: string): void {
    this.pickerOpen = false;
    if (id === this.selectedSemesterId) {
      return;
    }
    this.selectedSemesterId = id;
    if (!this.showWeb) {
      this.startInitialLoad();
      return;
    }
    this.searchFirstPage(this.filters.copy());
  }

  private refresh(): void {
    if (this.loading) {
      return;
    }
    this.startInitialLoad();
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
      Text('全校排课查询')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text(this.filterCount > 0 ? `筛选 ${this.filterCount}` : '筛选')
        .fontSize(13)
        .fontColor(AppColor.seed)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.openFilterSheet();
        })
      Button('刷新')
        .fontSize(12)
        .height(32)
        .padding({ left: 14, right: 14 })
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .margin({ left: 2 })
        .onClick(() => {
          this.refresh();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 14, top: 6, bottom: 6 })
  }

  @Builder
  private semesterBar() {
    Column() {
      Row() {
        Column({ space: 2 }) {
          Text('学期')
            .fontSize(11)
            .fontColor(AppColor.textTertiary)
          Text(this.selectedSemesterLabel())
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('切换')
          .fontSize(12)
          .fontColor(AppColor.seed)
          .padding({ left: 8, right: 4, top: 6, bottom: 6 })
        Text('▾')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(AppColor.card)
      .borderRadius(16)
      .onClick(() => {
        if (this.semesters.length > 0 && !this.loading) {
          this.pickerOpen = true;
        } else if (!this.loading) {
          this.startInitialLoad();
        }
      })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 8 })
  }

  @Builder
  private loadingState() {
    Column({ space: 12 }) {
      LoadingProgress()
        .width(30)
        .height(30)
        .color(AppColor.seed)
      Text('正在查询全校排课…')
        .fontSize(13)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private errorState() {
    Column({ space: 12 }) {
      Text('!')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.error)
        .width(46)
        .height(46)
        .textAlign(TextAlign.Center)
        .backgroundColor('#FFDAD6')
        .borderRadius(23)
      Text(this.errorMessage)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(21)
        .width('86%')
      Button('重试')
        .fontSize(14)
        .height(40)
        .padding({ left: 24, right: 24 })
        .backgroundColor(AppColor.seed)
        .fontColor(Color.White)
        .onClick(() => {
          this.startInitialLoad();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: 20, right: 20 })
  }

  @Builder
  private emptyState() {
    Column({ space: 10 }) {
      Text('暂无排课数据')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
      Text(this.filterCount > 0 ? '当前筛选条件下没有匹配课程' : '当前学期还没有可查询的排课数据')
        .fontSize(13)
        .fontColor(AppColor.textTertiary)
        .textAlign(TextAlign.Center)
      Button('刷新')
        .fontSize(14)
        .height(40)
        .padding({ left: 24, right: 24 })
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .margin({ top: 4 })
        .onClick(() => {
          this.startInitialLoad();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: 20, right: 20 })
  }

  @Builder
  private listFooter() {
    Column({ space: 6 }) {
      if (this.loadingMore) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(AppColor.seed)
          Text('正在加载更多…')
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
        }
      } else if (this.loadMoreError.length > 0) {
        Text(this.loadMoreError)
          .fontSize(12)
          .fontColor(AppColor.error)
          .textAlign(TextAlign.Center)
        Text('点击重试')
          .fontSize(12)
          .fontColor(AppColor.seed)
          .padding({ top: 2, bottom: 2 })
          .onClick(() => {
            this.loadMoreManual();
          })
      } else if (this.hasMore) {
        Text('上拉加载更多')
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
          .padding(8)
          .onClick(() => {
            this.loadMoreManual();
          })
      } else {
        Text(`已加载全部 ${this.total} 门课程`)
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
          .padding(8)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 6, bottom: 10 })
  }

  @Builder
  private contentArea() {
    Column() {
      if (this.loading && this.rows.length === 0) {
        this.loadingState()
      } else if (this.errorMessage.length > 0 && this.rows.length === 0) {
        this.errorState()
      } else if (this.rows.length === 0) {
        this.emptyState()
      } else {
        List({ space: 10 }) {
          ForEach(this.rows, (row: SyllabusCourseRow) => {
            ListItem() {
              SyllabusCourseCard({ row: row })
            }
          }, (row: SyllabusCourseRow) => `${row.lessonId}|${row.courseSequence}|${row.courseName}`)
          ListItem() {
            this.listFooter()
          }
        }
        .width('100%')
        .height('100%')
        .padding({ left: 14, right: 14, top: 4, bottom: 16 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => {
          this.loadMoreManual();
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private semesterPicker() {
    if (this.pickerOpen) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.pickerOpen = false;
          })
        Column({ space: 10 }) {
          Row() {
            Text('选择学期')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.pickerOpen = false;
              })
          }
          .width('100%')
          Scroll() {
            Column({ space: 6 }) {
              ForEach(this.semesters, (s: SyllabusSemesterOption) => {
                Row() {
                  Text(s.label.length > 0 ? s.label : s.id)
                    .fontSize(14)
                    .fontWeight(s.id === this.selectedSemesterId ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(s.id === this.selectedSemesterId ? AppColor.seed : AppColor.text)
                    .layoutWeight(1)
                  if (s.id === this.selectedSemesterId) {
                    Text('✓')
                      .fontSize(14)
                      .fontColor(AppColor.seed)
                  }
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 12, bottom: 12 })
                .backgroundColor(s.id === this.selectedSemesterId ? AppColor.brandLight : AppColor.surfaceVariant)
                .borderRadius(12)
                .onClick(() => {
                  this.chooseSemester(s.id);
                })
              }, (s: SyllabusSemesterOption) => s.id)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 380 })
          .scrollBar(BarState.Off)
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
  private filterField(label: string, value: string, onChange: (v: string) => void) {
    Column({ space: 5 }) {
      Text(label)
        .fontSize(12)
        .fontColor(AppColor.textSecondary)
      TextInput({ text: value })
        .fontSize(14)
        .fontColor(AppColor.text)
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(12)
        .height(44)
        .padding({ left: 12, right: 12 })
        .onChange((v: string) => {
          onChange(v);
        })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private filterSheet() {
    if (this.filterOpen) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.filterOpen = false;
          })
        Column({ space: 10 }) {
          Row() {
            Text('筛选条件')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.filterOpen = false;
              })
          }
          .width('100%')
          Scroll() {
            Column({ space: 10 }) {
              this.filterField('课程序号', this.draftLessonNo, (v: string) => {
                this.draftLessonNo = v;
              })
              this.filterField('课程名称', this.draftCourseName, (v: string) => {
                this.draftCourseName = v;
              })
              this.filterField('课程代码', this.draftCourseCode, (v: string) => {
                this.draftCourseCode = v;
              })
              this.filterField('课程类别', this.draftCourseType, (v: string) => {
                this.draftCourseType = v;
              })
              this.filterField('教学班', this.draftTeachClass, (v: string) => {
                this.draftTeachClass = v;
              })
              this.filterField('教师', this.draftTeacher, (v: string) => {
                this.draftTeacher = v;
              })
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 430 })
          .scrollBar(BarState.Off)
          Button('查询')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(AppColor.seed)
            .height(46)
            .width('100%')
            .borderRadius(14)
            .margin({ top: 4 })
            .onClick(() => {
              this.submitFilters();
            })
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16, bottom: 24 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private hiddenWeb() {
    if (this.showWeb) {
      Web({ src: this.webUrl, controller: this.ctl })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .userAgent(DESKTOP_UA)
        .mixedMode(MixedMode.All)
        .width(1)
        .height(1)
        .opacity(0.01)
        .position({ x: 0, y: 0 })
        .onPageEnd((e) => {
          this.onWebPageEnd(e.url);
        })
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.headerBar()
        this.semesterBar()
        if (this.total > 0 && !this.loading) {
          Column() {
            Text(`共 ${this.total} 门课程`)
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
              .width('100%')
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: 2 })
        }
        this.contentArea()
      }
      .width('100%')
      .height('100%')

      this.semesterPicker()
      this.filterSheet()
      this.hiddenWeb()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}