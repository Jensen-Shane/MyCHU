import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { CourseGrade, GradeReport, TermSummary } from '../model/Grade';
import { AuthService } from '../services/AuthService';
import { GradeParser } from '../services/GradeParser';
import { GradeStore } from '../services/GradeStore';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const GRADE_URL: string = 'http://bkjw.chd.edu.cn/eams/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';

const EXTRACT_GRADES_SCRIPT: string = `(function () {
  try {
    var tables = [];
    var ts = document.querySelectorAll('table');
    for (var i = 0; i < ts.length; i++) {
      var rows = [];
      var trs = ts[i].querySelectorAll('tr');
      for (var j = 0; j < trs.length; j++) {
        var cells = [];
        var ch = trs[j].children;
        for (var k = 0; k < ch.length; k++) {
          var tag = ch[k].tagName ? ch[k].tagName.toUpperCase() : '';
          if (tag === 'TD' || tag === 'TH') {
            var txt = String(ch[k].innerText || ch[k].textContent || '').replace(/\\s+/g, ' ').trim();
            cells.push(txt);
          }
        }
        if (cells.length > 0) rows.push(cells);
      }
      if (rows.length > 0) tables.push(rows);
    }
    var textHead = document.body ? String(document.body.innerText || '').substring(0, 120) : '';
    return JSON.stringify({
      title: String(document.title || ''),
      url: String(location.href),
      ready: String(document.readyState || ''),
      tables: tables,
      textHead: textHead
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()`;

class GradesPayload {
  title: string = '';
  url: string = '';
  ready: string = '';
  tables: string[][][] = [];
  textHead: string = '';
  error: string = '';
}

class DetailRow {
  label: string;
  value: string;

  constructor(label: string, value: string) {
    this.label = label;
    this.value = value;
  }
}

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

function parseGradesPayload(raw: string): GradesPayload | null {
  const text = unwrapJsResult(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const p = new GradesPayload();
    p.title = typeof obj['title'] === 'string' ? obj['title'] as string : '';
    p.url = typeof obj['url'] === 'string' ? obj['url'] as string : '';
    p.ready = typeof obj['ready'] === 'string' ? obj['ready'] as string : '';
    p.textHead = typeof obj['textHead'] === 'string' ? obj['textHead'] as string : '';
    p.error = typeof obj['error'] === 'string' ? obj['error'] as string : '';
    const rawTables = obj['tables'];
    if (Array.isArray(rawTables)) {
      for (const rawTable of rawTables as Object[]) {
        if (!Array.isArray(rawTable)) {
          continue;
        }
        const table: string[][] = [];
        for (const rawRow of rawTable as Object[]) {
          if (!Array.isArray(rawRow)) {
            continue;
          }
          const row: string[] = [];
          for (const rawCell of rawRow as Object[]) {
            if (rawCell === null || rawCell === undefined) {
              row.push('');
            } else {
              row.push(`${rawCell as Object}`);
            }
          }
          table.push(row);
        }
        p.tables.push(table);
      }
    }
    return p;
  } catch (e) {
    return null;
  }
}

@Entry
@Component
struct GradesPage {
  @StorageLink('isLoggedIn') isLoggedIn: boolean = false;
  @State report: GradeReport | null = null;
  @State loading: boolean = false;
  @State errorMessage: string = '';
  @State selectedTerm: string = '';
  @State sheetGrade: CourseGrade | null = null;
  @State showWeb: boolean = false;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private gen: number = 0;
  private driveGen: number = -1;
  private cachedAt: string = '';
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    const cached = GradeStore.load();
    if (cached !== null) {
      this.report = cached;
      this.cachedAt = GradeStore.fetchedAt();
    }
    this.startLoad();
  }

  aboutToDisappear(): void {
    this.gen++;
    this.showWeb = false;
  }

  private async startLoad(): Promise<void> {
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再查看成绩。';
      return;
    }
    this.loading = this.report === null;
    this.errorMessage = '';
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.errorMessage = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    this.gen++;
    const gen = this.gen;
    this.loading = true;
    this.errorMessage = '';
    this.driveGen = -1;
    this.ctl = new webview.WebviewController();
    this.showWeb = true;
    hilog.info(0x0000, TAG, 'grades load start gen=%{public}d', gen);
  }

  private async recoverGradesAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    const res = await this.authGuard.recover(() => {
      this.gen++;
      this.loading = true;
      this.errorMessage = '';
      this.driveGen = -1;
      try {
        this.ctl.loadUrl(`${GRADE_URL}&_=${Date.now()}`);
      } catch (e) {
        this.ctl = new webview.WebviewController();
        this.showWeb = true;
      }
      hilog.info(0x0000, TAG, 'grades auth recovered gen=%{public}d', this.gen);
    });
    if (!res.ok) {
      this.failLoad(this.gen, res.message);
      this.authGuard.promptIfNeeded(res);
    }
  }

  private failLoad(gen: number, message: string): void {
    if (gen !== this.gen) {
      return;
    }
    this.gen++;
    this.loading = false;
    this.showWeb = false;
    this.errorMessage = message;
    hilog.info(0x0000, TAG, 'grades load fail: %{public}s', message);
  }

  private finishLoad(gen: number, report: GradeReport): void {
    if (gen !== this.gen) {
      return;
    }
    this.gen++;
    this.report = report;
    this.loading = false;
    this.showWeb = false;
    this.errorMessage = '';
    GradeStore.save(report);
    this.cachedAt = GradeStore.fetchedAt();
    if (this.selectedTerm.length > 0 && this.terms().indexOf(this.selectedTerm) < 0) {
      this.selectedTerm = '';
    }
    hilog.info(0x0000, TAG, 'grades load ok major=%{public}d minor=%{public}d summaries=%{public}d',
      report.majorGrades.length, report.minorGrades.length, report.termSummaries.length);
  }

  private async evalJs(script: string): Promise<string> {
    try {
      return await this.ctl.runJavaScript(script);
    } catch (e) {
      return '';
    }
  }

  private onPageEnd(url: string): void {
    hilog.info(0x0000, TAG, 'grades web end url=%{public}s', url);
    if (AuthService.isLoginRedirectUrl(url)) {
      this.recoverGradesAuth();
      return;
    }
    if (url.indexOf('bkjw.chd.edu.cn') >= 0) {
      this.authGuard.markHealthy();
      if (this.driveGen === this.gen) {
        return;
      }
      this.driveGen = this.gen;
      this.driveExtract(this.gen);
    }
  }

  private async driveExtract(gen: number): Promise<void> {
    const deadline = Date.now() + 18000;
    let lastError = '';
    let lastDiag = '';
    let lastLog = 0;
    try {
      while (Date.now() < deadline && gen === this.gen) {
        const raw = await this.evalJs(EXTRACT_GRADES_SCRIPT);
        const payload = parseGradesPayload(raw);
        if (payload !== null) {
          lastDiag = `title=${payload.title} url=${payload.url} tables=${payload.tables.length} head=${payload.textHead}`;
          if (Date.now() - lastLog > 2500) {
            lastLog = Date.now();
            hilog.info(0x0000, TAG, 'grades diag tables=%{public}d url=%{public}s',
              payload.tables.length, payload.url);
          }
          if (payload.tables.length > 0) {
            try {
              const report = GradeParser.parseTables(payload.tables);
              this.finishLoad(gen, report);
              return;
            } catch (e) {
              lastError = `${e}`;
            }
          }
        }
        await sleep(400);
      }
      if (gen === this.gen) {
        const msg = lastError.length > 0 ? `成绩解析失败：${lastError}` : '成绩页面加载超时，请稍后重试。';
        hilog.info(0x0000, TAG, 'grades timeout diag: %{public}s', lastDiag);
        this.failLoad(gen, msg);
      }
    } catch (e) {
      this.failLoad(gen, `成绩加载异常：${e}`);
    }
  }

  private terms(): string[] {
    const r = this.report;
    if (r === null) {
      return [];
    }
    const set: Set<string> = new Set<string>();
    for (const g of r.majorGrades) {
      if (g.term.length > 0) {
        set.add(g.term);
      }
    }
    for (const g of r.minorGrades) {
      if (g.term.length > 0) {
        set.add(g.term);
      }
    }
    const list: string[] = [];
    set.forEach((t: string) => {
      list.push(t);
    });
    list.sort((a: string, b: string) => b.localeCompare(a));
    return list;
  }

  private visibleMajor(): CourseGrade[] {
    const r = this.report;
    if (r === null) {
      return [];
    }
    if (this.selectedTerm.length === 0) {
      return r.majorGrades;
    }
    const out: CourseGrade[] = [];
    for (const g of r.majorGrades) {
      if (g.term === this.selectedTerm) {
        out.push(g);
      }
    }
    return out;
  }

  private visibleMinor(): CourseGrade[] {
    const r = this.report;
    if (r === null) {
      return [];
    }
    if (this.selectedTerm.length === 0) {
      return r.minorGrades;
    }
    const out: CourseGrade[] = [];
    for (const g of r.minorGrades) {
      if (g.term === this.selectedTerm) {
        out.push(g);
      }
    }
    return out;
  }

  private groups(): TermGroup[] {
    const out: TermGroup[] = [];
    const list = this.visibleMajor();
    const terms = this.terms();
    const used: Set<string> = new Set<string>();
    for (const term of terms) {
      const items: CourseGrade[] = [];
      for (const g of list) {
        if (g.term === term) {
          items.push(g);
        }
      }
      if (items.length > 0) {
        out.push(new TermGroup(term, items));
        used.add(term);
      }
    }
    const termless: CourseGrade[] = [];
    for (const g of list) {
      if (g.term.length === 0 || !used.has(g.term)) {
        if (g.term.length === 0) {
          termless.push(g);
        }
      }
    }
    if (termless.length > 0) {
      out.push(new TermGroup('未分学期', termless));
    }
    return out;
  }

  private summaryFor(term: string): TermSummary | null {
    const r = this.report;
    if (r === null) {
      return null;
    }
    return r.termSummaryFor(term);
  }

  private weightedFor(term: string): string {
    const r = this.report;
    if (r === null) {
      return '';
    }
    return r.weightedGpaForTerm(term);
  }

  private scoreColor(score: string): string {
    const n = Number(score.trim());
    if (score.trim().length > 0 && !isNaN(n) && n < 60) {
      return AppColor.error;
    }
    return AppColor.text;
  }

  private fetchedLabel(): string {
    if (this.cachedAt.length === 0) {
      return '';
    }
    const d = new Date(this.cachedAt);
    if (isNaN(d.getTime())) {
      return '';
    }
    const hh = `${d.getHours()}`.padStart(2, '0');
    const mm = `${d.getMinutes()}`.padStart(2, '0');
    return `${d.getMonth() + 1}月${d.getDate()}日 ${hh}:${mm} 更新`;
  }

  private detailRows(g: CourseGrade): DetailRow[] {
    const rows: DetailRow[] = [];
    if (g.term.length > 0) {
      rows.push(new DetailRow('学年学期', g.term));
    }
    if (g.courseCode.length > 0) {
      rows.push(new DetailRow('课程代码', g.courseCode));
    }
    if (g.courseSequence.length > 0) {
      rows.push(new DetailRow('课程序号', g.courseSequence));
    }
    if (g.category.length > 0) {
      rows.push(new DetailRow('课程类别', g.category));
    }
    if (g.credit.length > 0) {
      rows.push(new DetailRow('学分', g.credit));
    }
    if (g.teacher.length > 0) {
      rows.push(new DetailRow('任课教师', g.teacher));
    }
    if (g.scoreSystem.length > 0) {
      rows.push(new DetailRow('成绩记分制', g.scoreSystem));
    }
    if (g.midtermScore.length > 0) {
      rows.push(new DetailRow('期中成绩', g.midtermScore));
    }
    if (g.finalExamScore.length > 0) {
      rows.push(new DetailRow('期末成绩', g.finalExamScore));
    }
    if (g.usualScore.length > 0) {
      rows.push(new DetailRow('平时成绩', g.usualScore));
    }
    if (g.totalScore.length > 0) {
      rows.push(new DetailRow('总评成绩', g.totalScore));
    }
    if (g.labScore.length > 0) {
      rows.push(new DetailRow('实验成绩', g.labScore));
    }
    if (g.finalScore.length > 0) {
      rows.push(new DetailRow('最终成绩', g.finalScore));
    }
    if (g.gradePoint.length > 0) {
      rows.push(new DetailRow('绩点', g.gradePoint));
    }
    if (g.makeupScore.length > 0) {
      rows.push(new DetailRow('补考成绩', g.makeupScore));
    }
    if (g.retakeStatus.length > 0) {
      rows.push(new DetailRow('是否重修', g.retakeStatus));
    }
    if (g.note.length > 0) {
      rows.push(new DetailRow('备注', g.note));
    }
    return rows;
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
      Text('成绩')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      if (this.loading && this.report !== null) {
        LoadingProgress()
          .width(20)
          .height(20)
          .color(AppColor.seed)
          .margin({ right: 8 })
      }
      Button('刷新')
        .fontSize(12)
        .height(32)
        .padding({ left: 14, right: 14 })
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .onClick(() => {
          if (!this.loading) {
            this.startLoad();
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 14, top: 6, bottom: 6 })
  }

  @Builder
  private loadingState() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(44)
        .height(44)
        .color(AppColor.seed)
      Text('正在读取成绩…')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
      Text('正在通过教务系统获取你的成绩单，通常需要 3~10 秒。')
        .fontSize(12)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 48, bottom: 48, left: 24, right: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private errorState() {
    Column({ space: 12 }) {
      Text('成绩加载失败')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Text(this.errorMessage.length > 0 ? this.errorMessage : '请稍后重试')
        .fontSize(13)
        .fontColor(AppColor.error)
        .textAlign(TextAlign.Center)
        .lineHeight(19)
      Button('重新加载')
        .fontSize(14)
        .height(40)
        .backgroundColor(AppColor.seed)
        .onClick(() => {
          this.startLoad();
        })
    }
    .width('100%')
    .padding({ top: 40, bottom: 40, left: 24, right: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private overviewCard() {
    if (this.report !== null && this.report.enrollmentSummary !== null) {
      Column({ space: 14 }) {
        Text('在校总览')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.navy)
        Row() {
          Column({ space: 2 }) {
            Text('平均绩点')
              .fontSize(12)
              .fontColor(AppColor.seedDark)
            Text(this.report.enrollmentSummary.averageGpa.length > 0 ? this.report.enrollmentSummary.averageGpa : '—')
              .fontSize(36)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.navy)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(5)

          Column({ space: 8 }) {
            Column({ space: 1 }) {
              Text('总学分')
                .fontSize(11)
                .fontColor(AppColor.seedDark)
              Text(this.report.enrollmentSummary.totalCredits.length > 0 ? this.report.enrollmentSummary.totalCredits : '—')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.navy)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            Column({ space: 1 }) {
              Text('课程数')
                .fontSize(11)
                .fontColor(AppColor.seedDark)
              Text(this.report.enrollmentSummary.courseCount.length > 0 ? this.report.enrollmentSummary.courseCount : '—')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.navy)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(4)
          .padding({ left: 18 })
          .border({ width: { left: 1 }, color: 'rgba(10,92,173,0.18)' })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(18)
      .backgroundColor(AppColor.brandLight)
      .borderRadius(24)
    }
  }

  @Builder
  private termOverviewCard() {
    Column({ space: 12 }) {
      Scroll() {
        Row({ space: 8 }) {
          Text('全部学期')
            .fontSize(12)
            .fontWeight(this.selectedTerm.length === 0 ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.selectedTerm.length === 0 ? Color.White : AppColor.textSecondary)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor(this.selectedTerm.length === 0 ? AppColor.seed : AppColor.card)
            .borderRadius(16)
            .onClick(() => {
              this.selectedTerm = '';
            })
          ForEach(this.terms(), (term: string) => {
            Text(term)
              .fontSize(12)
              .fontWeight(this.selectedTerm === term ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.selectedTerm === term ? Color.White : AppColor.textSecondary)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .backgroundColor(this.selectedTerm === term ? AppColor.seed : AppColor.card)
              .borderRadius(16)
              .onClick(() => {
                this.selectedTerm = term;
              })
          }, (term: string) => term)
        }
        .padding({ left: 2, right: 2 })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      if (this.selectedTerm.length > 0) {
        Column({ space: 10 }) {
          Row() {
            this.metricBlock('平均绩点', this.summaryFor(this.selectedTerm)?.averageGpa ?? '—')
            this.metricBlock('加权绩点', this.weightedFor(this.selectedTerm).length > 0 ? this.weightedFor(this.selectedTerm) : '—')
            this.metricBlock('学分', this.summaryFor(this.selectedTerm)?.totalCredits ?? '—')
            this.metricBlock('课程数', this.summaryFor(this.selectedTerm)?.courseCount ?? `${this.visibleMajor().length}`)
          }
          .width('100%')

          Text('加权绩点按主修课程学分计算，已排除科学探索与技术创新、社会科学与公共责任、经典阅读与写作沟通三类课程')
            .fontSize(10.5)
            .fontColor(AppColor.textTertiary)
            .lineHeight(15)
            .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(AppColor.card)
        .borderRadius(16)
      } else {
        Text(`共 ${this.report !== null ? this.report.majorGrades.length : 0} 门主修课程，选择上方学期查看学期绩点与加权绩点`)
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(AppColor.surfaceVariant)
    .borderRadius(20)
  }

  @Builder
  private metricBlock(label: string, value: string) {
    Column({ space: 3 }) {
      Text(value)
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .maxLines(1)
      Text(label)
        .fontSize(11)
        .fontColor(AppColor.textSecondary)
    }
    .layoutWeight(1)
  }

  @Builder
  private gradeCard(g: CourseGrade) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(g.courseName.length > 0 ? g.courseName : '未命名课程')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 6 }) {
          if (g.courseCode.length > 0) {
            Text(g.courseCode)
              .fontSize(11)
              .fontColor(AppColor.textTertiary)
          }
          if (g.category.length > 0) {
            Text(g.category)
              .fontSize(11)
              .fontColor(AppColor.textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
        Row({ space: 8 }) {
          if (g.credit.length > 0) {
            Text(`${g.credit} 学分`)
              .fontSize(11)
              .fontColor(AppColor.textSecondary)
          }
          if (g.teacher.length > 0) {
            Text(g.teacher)
              .fontSize(11)
              .fontColor(AppColor.textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 2 }) {
        Text(g.displayScore().length > 0 ? g.displayScore() : '—')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.scoreColor(g.displayScore()))
        Text(g.gradePoint.length > 0 ? `绩点 ${g.gradePoint}` : ' ')
          .fontSize(11)
          .fontColor(AppColor.textSecondary)
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(AppColor.card)
    .borderRadius(16)
    .onClick(() => {
      this.sheetGrade = g;
    })
  }

  @Builder
  private gradeList() {
    Column({ space: 12 }) {
      Row() {
        Text('主修成绩')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
        Text(` ${this.visibleMajor().length}`)
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
      }
      .width('100%')

      if (this.visibleMajor().length === 0) {
        Text(this.selectedTerm.length === 0 ? '暂无成绩' : '该学期暂无成绩')
          .fontSize(13)
          .fontColor(AppColor.textTertiary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 20, bottom: 20 })
      } else if (this.selectedTerm.length > 0) {
        ForEach(this.visibleMajor(), (g: CourseGrade) => {
          this.gradeCard(g)
        }, (g: CourseGrade) => `${g.term}|${g.courseCode}|${g.courseSequence}|${g.courseName}`)
      } else {
        ForEach(this.groups(), (group: TermGroup) => {
          Column({ space: 8 }) {
            Row() {
              Text(group.term)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.textSecondary)
                .layoutWeight(1)
              if (this.weightedFor(group.term).length > 0) {
                Text(`加权 ${this.weightedFor(group.term)}`)
                  .fontSize(11)
                  .fontColor(AppColor.seed)
              }
            }
            .width('100%')
            .padding({ top: 4 })
            ForEach(group.items, (g: CourseGrade) => {
              this.gradeCard(g)
            }, (g: CourseGrade) => `${g.term}|${g.courseCode}|${g.courseSequence}|${g.courseName}`)
          }
          .width('100%')
        }, (group: TermGroup) => group.term)
      }

      if (this.visibleMinor().length > 0) {
        Row() {
          Text('辅修成绩')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Text(` ${this.visibleMinor().length}`)
            .fontSize(12)
            .fontColor(AppColor.textTertiary)
        }
        .width('100%')
        .padding({ top: 8 })
        ForEach(this.visibleMinor(), (g: CourseGrade) => {
          this.gradeCard(g)
        }, (g: CourseGrade) => `minor|${g.term}|${g.courseCode}|${g.courseSequence}|${g.courseName}`)
      }

      if (this.report !== null && this.report.statisticsAt.length > 0) {
        Text(`数据统计时间：${this.report.statisticsAt}`)
          .fontSize(11)
          .fontColor(AppColor.textTertiary)
          .width('100%')
          .padding({ top: 4 })
      }
      if (this.report !== null && this.fetchedLabel().length > 0) {
        Text(`本机 ${this.fetchedLabel()}`)
          .fontSize(11)
          .fontColor(AppColor.textTertiary)
          .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  private detailSheet() {
    if (this.sheetGrade !== null) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.sheetGrade = null;
          })
        Column({ space: 12 }) {
          Row() {
            Column({ space: 3 }) {
              Text(this.sheetGrade.courseName.length > 0 ? this.sheetGrade.courseName : '未命名课程')
                .fontSize(19)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.text)
              if (this.sheetGrade.term.length > 0) {
                Text(this.sheetGrade.term)
                  .fontSize(12)
                  .fontColor(AppColor.textSecondary)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Text('✕')
              .fontSize(16)
              .fontColor(AppColor.textTertiary)
              .padding(4)
              .onClick(() => {
                this.sheetGrade = null;
              })
          }
          .width('100%')

          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text(this.sheetGrade.displayScore().length > 0 ? this.sheetGrade.displayScore() : '—')
                .fontSize(26)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.scoreColor(this.sheetGrade.displayScore()))
              Text('最终成绩')
                .fontSize(11)
                .fontColor(AppColor.textSecondary)
            }
            .layoutWeight(1)
            .padding(12)
            .backgroundColor(AppColor.brandLight)
            .borderRadius(14)
            Column({ space: 2 }) {
              Text(this.sheetGrade.gradePoint.length > 0 ? this.sheetGrade.gradePoint : '—')
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.seed)
              Text('绩点')
                .fontSize(11)
                .fontColor(AppColor.textSecondary)
            }
            .layoutWeight(1)
            .padding(12)
            .backgroundColor(AppColor.brandLight)
            .borderRadius(14)
            Column({ space: 2 }) {
              Text(this.sheetGrade.credit.length > 0 ? this.sheetGrade.credit : '—')
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.text)
              Text('学分')
                .fontSize(11)
                .fontColor(AppColor.textSecondary)
            }
            .layoutWeight(1)
            .padding(12)
            .backgroundColor(AppColor.surfaceVariant)
            .borderRadius(14)
          }
          .width('100%')

          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.detailRows(this.sheetGrade), (row: DetailRow) => {
                Row({ space: 10 }) {
                  Text(row.label)
                    .fontSize(12)
                    .fontColor(AppColor.textTertiary)
                    .width(74)
                  Text(row.value)
                    .fontSize(13)
                    .fontColor(AppColor.text)
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }, (row: DetailRow) => row.label)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColor.surfaceVariant)
            .borderRadius(14)
          }
          .width('100%')
          .constraintSize({ maxHeight: 300 })
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 18, bottom: 30 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private importerWeb() {
    if (this.showWeb) {
      Web({ src: GRADE_URL, controller: this.ctl })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .userAgent(DESKTOP_UA)
        .mixedMode(MixedMode.All)
        .width(1)
        .height(1)
        .opacity(0.01)
        .position({ x: 0, y: 0 })
        .onPageEnd((e) => {
          this.onPageEnd(e.url);
        })
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.headerBar()
        if (this.report === null) {
          Column() {
            if (this.loading) {
              this.loadingState()
            } else {
              this.errorState()
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })
        } else {
          Scroll() {
            Column({ space: 12 }) {
              if (this.errorMessage.length > 0) {
                Row() {
                  Text(this.errorMessage)
                    .fontSize(12)
                    .fontColor(AppColor.error)
                    .layoutWeight(1)
                  Text('重试')
                    .fontSize(12)
                    .fontColor(AppColor.seed)
                    .fontWeight(FontWeight.Medium)
                    .padding({ left: 8 })
                    .onClick(() => {
                      this.startLoad();
                    })
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .backgroundColor('#FFEBEE')
                .borderRadius(12)
              }
              this.overviewCard()
              this.termOverviewCard()
              this.gradeList()
              Blank().height(40)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 8 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
      .width('100%')
      .height('100%')

      this.detailSheet()
      this.importerWeb()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}

class TermGroup {
  term: string;
  items: CourseGrade[];

  constructor(term: string, items: CourseGrade[]) {
    this.term = term;
    this.items = items;
  }
}