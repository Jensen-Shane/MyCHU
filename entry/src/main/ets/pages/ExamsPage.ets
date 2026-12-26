import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  AcademicExam,
  ExamBatchOption,
  ExamDateUtil,
  ExamSemesterOption
} from '../model/Exam';
import { ExamParser } from '../services/ExamParser';
import { cleanScheduleLocation } from '../model/Schedule';

const TAG: string = 'MyCHU';
const EXAM_OVERVIEW_URL: string = 'http://bkjw.chd.edu.cn/eams/stdExamTable.action';
const EXAM_DETAIL_URL: string = 'http://bkjw.chd.edu.cn/eams/stdExamTable!examTable.action';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';

const PROBE_EXAM_OVERVIEW_SCRIPT: string = `(function () {
  try {
    var semesters = [];
    var batches = [];
    var defaultSemester = '';
    var semSelect = document.querySelector('select[name="semester.id"]');
    if (semSelect) {
      var opts = semSelect.options || [];
      for (var i = 0; i < opts.length; i++) {
        var v = String(opts[i].value || '').trim();
        if (!v) continue;
        var lab = String(opts[i].textContent || '').replace(/\\s+/g, ' ').trim();
        semesters.push({ id: v, label: lab, selected: !!opts[i].selected });
        if (opts[i].selected) defaultSemester = v;
      }
    }
    if (semesters.length === 0) {
      var targetEl = document.querySelector('#semesterCalendar_target');
      var target = targetEl ? String(targetEl.value || '').trim() : '';
      var yearEl = document.querySelector('#semesterCalendar_year');
      var year = yearEl ? String(yearEl.value || '').trim() : '';
      var tds = document.querySelectorAll('#semesterCalendar_termTb td');
      for (var j = 0; j < tds.length; j++) {
        var val = String(tds[j].getAttribute('val') || '').trim();
        if (!val) continue;
        var term = String(tds[j].textContent || '').replace(/\\s+/g, ' ').trim();
        var label = (year === '' || term.indexOf(year) >= 0) ? term : (year + ' ' + term);
        semesters.push({ id: val, label: label, selected: val === target });
      }
      if (target) defaultSemester = target;
    }
    if (defaultSemester === '') {
      var hid = document.querySelector('input[name="semester.id"]');
      if (hid && hid.value) defaultSemester = String(hid.value).trim();
    }
    if (semesters.length === 0 && defaultSemester !== '') {
      var labelText = '';
      var allInputs = document.querySelectorAll('input');
      for (var k = 0; k < allInputs.length; k++) {
        var iv = String(allInputs[k].value || '').trim();
        if (iv.indexOf('学年') >= 0 && iv.indexOf('学期') >= 0) {
          labelText = iv;
          break;
        }
      }
      semesters.push({ id: defaultSemester, label: labelText, selected: true });
    }
    var batchSelect = document.querySelector('select[name="examBatch.id"]');
    if (batchSelect) {
      var bopts = batchSelect.options || [];
      for (var b = 0; b < bopts.length; b++) {
        var bv = String(bopts[b].value || '').trim();
        if (!bv) continue;
        var bl = String(bopts[b].textContent || '').replace(/\\s+/g, ' ').trim();
        batches.push({ id: bv, label: bl, selected: !!bopts[b].selected });
      }
    }
    var tables = [];
    var ts = document.querySelectorAll('table');
    for (var ti = 0; ti < ts.length; ti++) {
      var rows = [];
      var trs = ts[ti].querySelectorAll('tr');
      for (var r = 0; r < trs.length; r++) {
        var cells = [];
        var ch = trs[r].children;
        for (var c = 0; c < ch.length; c++) {
          var tag = ch[c].tagName ? ch[c].tagName.toUpperCase() : '';
          if (tag === 'TD' || tag === 'TH') {
            cells.push(String(ch[c].innerText || ch[c].textContent || '').replace(/\\s+/g, ' ').trim());
          }
        }
        if (cells.length > 0) rows.push(cells);
      }
      if (rows.length > 0) tables.push(rows);
    }
    var selectNames = [];
    var selAll = document.querySelectorAll('select');
    for (var s = 0; s < selAll.length; s++) {
      selectNames.push(String(selAll[s].name || selAll[s].id || ''));
    }
    var textHead = document.body ? String(document.body.innerText || '').substring(0, 180) : '';
    return JSON.stringify({
      title: String(document.title || ''),
      url: String(location.href),
      ready: String(document.readyState || ''),
      semesters: semesters,
      batches: batches,
      defaultSemester: defaultSemester,
      tables: tables,
      selectNames: selectNames,
      textHead: textHead
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()`;

const EXTRACT_EXAM_DETAIL_SCRIPT: string = `(function () {
  try {
    var tables = [];
    var ts = document.querySelectorAll('table');
    for (var ti = 0; ti < ts.length; ti++) {
      var rows = [];
      var trs = ts[ti].querySelectorAll('tr');
      for (var r = 0; r < trs.length; r++) {
        var cells = [];
        var ch = trs[r].children;
        for (var c = 0; c < ch.length; c++) {
          var tag = ch[c].tagName ? ch[c].tagName.toUpperCase() : '';
          if (tag === 'TD' || tag === 'TH') {
            cells.push(String(ch[c].innerText || ch[c].textContent || '').replace(/\\s+/g, ' ').trim());
          }
        }
        if (cells.length > 0) rows.push(cells);
      }
      if (rows.length > 0) tables.push(rows);
    }
    var textHead = document.body ? String(document.body.innerText || '').substring(0, 220) : '';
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

class OverviewPayload {
  title: string = '';
  url: string = '';
  ready: string = '';
  semesters: ExamSemesterOption[] = [];
  batches: ExamBatchOption[] = [];
  defaultSemester: string = '';
  tables: string[][][] = [];
  selectNames: string[] = [];
  textHead: string = '';
  error: string = '';
}

class DetailPayload {
  title: string = '';
  url: string = '';
  ready: string = '';
  tables: string[][][] = [];
  textHead: string = '';
  error: string = '';
}

class ExamVisibleItem {
  exam: AcademicExam;
  urgency: string; // ongoing | week | upcoming | completed
  badge: string;

  constructor(exam: AcademicExam, urgency: string, badge: string) {
    this.exam = exam;
    this.urgency = urgency;
    this.badge = badge;
  }
}

class ExamVisibleResult {
  active: ExamVisibleItem[] = [];
  completed: AcademicExam[] = [];
}

class ExamSchedItem {
  exam: AcademicExam;
  start: Date;
  ongoing: boolean;
  index: number;

  constructor(exam: AcademicExam, start: Date, ongoing: boolean, index: number) {
    this.exam = exam;
    this.start = start;
    this.ongoing = ongoing;
    this.index = index;
  }
}

class ExamDetailRow {
  label: string;
  value: string;

  constructor(label: string, value: string) {
    this.label = label;
    this.value = value;
  }
}

function sleepMs(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

function unwrapExamJs(raw: string): string | null {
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

function parseTables(rawTables: Object | undefined): string[][][] {
  const out: string[][][] = [];
  if (!Array.isArray(rawTables)) {
    return out;
  }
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
      for (const cell of rawRow as Object[]) {
        row.push(cell === null || cell === undefined ? '' : `${cell as Object}`);
      }
      table.push(row);
    }
    out.push(table);
  }
  return out;
}

function parseOverviewPayload(raw: string): OverviewPayload | null {
  const text = unwrapExamJs(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const p = new OverviewPayload();
    p.title = typeof obj['title'] === 'string' ? obj['title'] as string : '';
    p.url = typeof obj['url'] === 'string' ? obj['url'] as string : '';
    p.ready = typeof obj['ready'] === 'string' ? obj['ready'] as string : '';
    p.defaultSemester = typeof obj['defaultSemester'] === 'string' ? obj['defaultSemester'] as string : '';
    p.textHead = typeof obj['textHead'] === 'string' ? obj['textHead'] as string : '';
    p.error = typeof obj['error'] === 'string' ? obj['error'] as string : '';
    const rawSem = obj['semesters'];
    if (Array.isArray(rawSem)) {
      for (const item of rawSem as Object[]) {
        if (item !== null && typeof item === 'object') {
          p.semesters.push(ExamSemesterOption.fromJson(item as Record<string, Object>));
        }
      }
    }
    const rawBatch = obj['batches'];
    if (Array.isArray(rawBatch)) {
      for (const item of rawBatch as Object[]) {
        if (item !== null && typeof item === 'object') {
          p.batches.push(ExamBatchOption.fromJson(item as Record<string, Object>));
        }
      }
    }
    const rawSelects = obj['selectNames'];
    if (Array.isArray(rawSelects)) {
      for (const s of rawSelects as Object[]) {
        p.selectNames.push(`${s as Object}`);
      }
    }
    p.tables = parseTables(obj['tables']);
    return p;
  } catch (e) {
    return null;
  }
}

function parseDetailPayload(raw: string): DetailPayload | null {
  const text = unwrapExamJs(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const p = new DetailPayload();
    p.title = typeof obj['title'] === 'string' ? obj['title'] as string : '';
    p.url = typeof obj['url'] === 'string' ? obj['url'] as string : '';
    p.ready = typeof obj['ready'] === 'string' ? obj['ready'] as string : '';
    p.textHead = typeof obj['textHead'] === 'string' ? obj['textHead'] as string : '';
    p.error = typeof obj['error'] === 'string' ? obj['error'] as string : '';
    p.tables = parseTables(obj['tables']);
    return p;
  } catch (e) {
    return null;
  }
}

@Entry
@Component
struct ExamsPage {
  @StorageLink('isLoggedIn') isLoggedIn: boolean = false;
  @State semesters: ExamSemesterOption[] = [];
  @State batches: ExamBatchOption[] = [];
  @State defaultSemesterId: string = '';
  @State selectedSemesterId: string = '';
  @State selectedBatchId: string = '';
  @State exams: AcademicExam[] | null = null;
  @State loading: boolean = false;
  @State errorMessage: string = '';
  @State query: string = '';
  @State searchOpen: boolean = false;
  @State typeFilter: string = 'all';
  @State arrangedFilter: string = 'all';
  @State pickerMode: string = '';
  @State sheetExam: AcademicExam | null = null;
  @State showWeb: boolean = false;
  @State dataRevision: number = 0;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private webUrl: string = EXAM_OVERVIEW_URL;
  private gen: number = 0;
  private driveGen: number = -1;
  private phase: string = '';
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.startLoad();
  }

  aboutToDisappear(): void {
    this.gen++;
    this.showWeb = false;
  }

  private buildDetailUrl(semesterId: string, batchId: string): string {
    const batch = batchId.length > 0 ? batchId : '0';
    let url = EXAM_DETAIL_URL + '?';
    if (semesterId.length > 0) {
      url += `semester.id=${encodeURIComponent(semesterId)}&`;
    }
    url += `examBatch.id=${encodeURIComponent(batch)}&_=${Date.now()}`;
    return url;
  }

  private async startLoad(): Promise<void> {
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再查看考试安排。';
      return;
    }
    this.loading = true;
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
    this.exams = null;
    this.semesters = [];
    this.batches = [];
    this.defaultSemesterId = '';
    this.selectedSemesterId = '';
    this.selectedBatchId = '';
    this.typeFilter = 'all';
    this.arrangedFilter = 'all';
    this.phase = 'overview';
    this.driveGen = -1;
    this.webUrl = `${EXAM_OVERVIEW_URL}?_=${Date.now()}`;
    this.ctl = new webview.WebviewController();
    this.showWeb = true;
    hilog.info(0x0000, TAG, 'exams load start gen=%{public}d', gen);
  }

  private async reloadDetail(): Promise<void> {
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证后再查看考试安排。';
      return;
    }
    this.loading = true;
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
    this.loading = true;
    this.errorMessage = '';
    this.exams = null;
    this.phase = 'detail';
    this.driveGen = -1;
    this.webUrl = this.buildDetailUrl(this.selectedSemesterId, this.selectedBatchId);
    this.ctl = new webview.WebviewController();
    this.showWeb = true;
    hilog.info(0x0000, TAG, 'exams detail reload semester=%{public}s batch=%{public}s',
      this.selectedSemesterId, this.selectedBatchId);
  }

  private async recoverWebAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    const res = await this.authGuard.recover(() => {
      this.gen++;
      this.loading = true;
      this.errorMessage = '';
      this.exams = null;
      this.semesters = [];
      this.batches = [];
      this.defaultSemesterId = '';
      this.selectedSemesterId = '';
      this.selectedBatchId = '';
      this.typeFilter = 'all';
      this.arrangedFilter = 'all';
      this.phase = 'overview';
      this.driveGen = -1;
      this.webUrl = `${EXAM_OVERVIEW_URL}?_=${Date.now()}`;
      try {
        this.ctl.loadUrl(this.webUrl);
      } catch (e) {
        this.ctl = new webview.WebviewController();
        this.showWeb = true;
      }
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
    hilog.info(0x0000, TAG, 'exams load fail: %{public}s', message);
  }

  private finishLoad(gen: number, list: AcademicExam[]): void {
    if (gen !== this.gen) {
      return;
    }
    this.gen++;
    this.exams = list;
    this.dataRevision++;
    this.loading = false;
    this.showWeb = false;
    this.errorMessage = '';
    hilog.info(0x0000, TAG, 'exams load ok count=%{public}d semester=%{public}s batch=%{public}s',
      list.length, this.selectedSemesterId, this.selectedBatchId);
  }

  private async evalJs(script: string): Promise<string> {
    try {
      return await this.ctl.runJavaScript(script);
    } catch (e) {
      return '';
    }
  }

  private onPageEnd(url: string): void {
    hilog.info(0x0000, TAG, 'exams web end url=%{public}s phase=%{public}s', url, this.phase);
    if (AuthService.isLoginRedirectUrl(url)) {
      this.recoverWebAuth();
      return;
    }
    if (url.indexOf('bkjw.chd.edu.cn') < 0) {
      return;
    }
    this.authGuard.markHealthy();
    if (this.driveGen === this.gen) {
      return;
    }
    if (this.phase === 'overview') {
      this.driveGen = this.gen;
      this.driveOverview(this.gen);
    } else if (this.phase === 'detail') {
      this.driveGen = this.gen;
      this.driveDetail(this.gen);
    }
  }

  private async driveOverview(gen: number): Promise<void> {
    const deadline = Date.now() + 15000;
    let payload: OverviewPayload | null = null;
    let lastDiag = '';
    try {
      while (Date.now() < deadline && gen === this.gen) {
        const raw = await this.evalJs(PROBE_EXAM_OVERVIEW_SCRIPT);
        const p = parseOverviewPayload(raw);
        if (p !== null) {
          payload = p;
          lastDiag = `title=${p.title} url=${p.url} ready=${p.ready} selects=${p.selectNames.join(',')} ` +
            `sem=${p.semesters.length} batch=${p.batches.length} tables=${p.tables.length} default=${p.defaultSemester}`;
          if (p.ready === 'complete') {
            await sleepMs(250);
            const raw2 = await this.evalJs(PROBE_EXAM_OVERVIEW_SCRIPT);
            const p2 = parseOverviewPayload(raw2);
            if (p2 !== null && p2.ready === 'complete') {
              payload = p2;
            }
            break;
          }
        }
        await sleepMs(350);
      }
      if (gen !== this.gen) {
        return;
      }
      if (payload === null) {
        this.failLoad(gen, '考试查询页加载超时，请稍后重试。');
        return;
      }
      hilog.info(0x0000, TAG, 'exams overview diag %{public}s', lastDiag);
      hilog.info(0x0000, TAG, 'exams overview head=%{public}s', payload.textHead);
      // 收集学期与批次选项
      const newSemesters: ExamSemesterOption[] = [];
      for (const s of payload.semesters) {
        newSemesters.push(s);
      }
      this.semesters = newSemesters;
      const newBatches: ExamBatchOption[] = [];
      for (const b of payload.batches) {
        newBatches.push(b);
      }
      this.batches = newBatches;
      let def = payload.defaultSemester;
      if (def.length === 0) {
        for (const s of this.semesters) {
          if (s.selected) {
            def = s.id;
            break;
          }
        }
      }
      if (def.length === 0 && this.semesters.length === 1) {
        def = this.semesters[0].id;
      }
      this.defaultSemesterId = def;
      this.selectedSemesterId = def;
      this.selectedBatchId = '';
      this.phase = 'detail';
      this.driveGen = -1;
      const detailUrl = this.buildDetailUrl(this.selectedSemesterId, '0');
      hilog.info(0x0000, TAG, 'exams go detail semester=%{public}s url=%{public}s',
        this.selectedSemesterId, detailUrl);
      try {
        this.ctl.loadUrl(detailUrl);
      } catch (e) {
        this.failLoad(gen, `打开考试安排页失败：${e}`);
      }
    } catch (e) {
      this.failLoad(gen, `考试查询页异常：${e}`);
    }
  }

  private async driveDetail(gen: number): Promise<void> {
    const startAt = Date.now();
    const deadline = startAt + 16000;
    let lastDiag = '';
    let lastLog = 0;
    let lastPayload: DetailPayload | null = null;
    let sawCompleteAt = 0;
    try {
      while (Date.now() < deadline && gen === this.gen) {
        const raw = await this.evalJs(EXTRACT_EXAM_DETAIL_SCRIPT);
        const p = parseDetailPayload(raw);
        if (p !== null) {
          lastPayload = p;
          lastDiag = `title=${p.title} url=${p.url} ready=${p.ready} tables=${p.tables.length} head=${p.textHead}`;
          if (Date.now() - lastLog > 2500) {
            lastLog = Date.now();
            hilog.info(0x0000, TAG, 'exams detail diag tables=%{public}d ready=%{public}s url=%{public}s',
              p.tables.length, p.ready, p.url);
          }
          if (AuthService.isLoginRedirectUrl(p.url)) {
            this.recoverWebAuth();
            return;
          }
          if (ExamParser.hasExamTable(p.tables)) {
            const list = ExamParser.parseTables(p.tables);
            this.finishLoad(gen, list);
            return;
          }
          if (p.ready === 'complete') {
            if (sawCompleteAt === 0) {
              sawCompleteAt = Date.now();
            } else if (Date.now() - sawCompleteAt > 1000) {
              const head = p.textHead;
              if (head.indexOf('统一身份认证') >= 0 || head.indexOf('用户登录') >= 0) {
                this.recoverWebAuth();
                return;
              }
              if (head.indexOf('系统错误') >= 0 || head.indexOf('系统异常') >= 0 ||
                head.indexOf('Exception') >= 0 || head.indexOf('错误') >= 0) {
                this.failLoad(gen, '教务系统返回异常，请稍后重试。');
                return;
              }
              // 页面已完整加载但仍没有考试表：该学期/批次没有考试安排。
              this.finishLoad(gen, []);
              return;
            }
          } else {
            sawCompleteAt = 0;
          }
        }
        await sleepMs(350);
      }
      if (gen === this.gen) {
        const diag = lastPayload !== null ? lastDiag : 'no payload';
        hilog.info(0x0000, TAG, 'exams detail timeout diag %{public}s', diag);
        this.failLoad(gen, '考试安排加载超时，请稍后重试。');
      }
    } catch (e) {
      this.failLoad(gen, `考试安排加载异常：${e}`);
    }
  }

  private selectedSemesterLabel(): string {
    for (const s of this.semesters) {
      if (s.id === this.selectedSemesterId) {
        return s.label.length > 0 ? s.label : '当前学期';
      }
    }
    return this.selectedSemesterId.length > 0 ? this.selectedSemesterId : '当前学期';
  }

  private isDefaultSemester(): boolean {
    return this.selectedSemesterId === this.defaultSemesterId;
  }

  private activeBatches(): ExamBatchOption[] {
    if (!this.isDefaultSemester()) {
      return [];
    }
    return this.batches;
  }

  private selectableBatches(): ExamBatchOption[] {
    const out: ExamBatchOption[] = [];
    for (const b of this.activeBatches()) {
      if (b.id !== '0') {
        out.push(b);
      }
    }
    return out;
  }

  private batchLabel(): string {
    if (this.selectedBatchId.length === 0) {
      return '全部批次';
    }
    for (const b of this.activeBatches()) {
      if (b.id === this.selectedBatchId) {
        return b.label.length > 0 ? b.label : '全部批次';
      }
    }
    return '全部批次';
  }

  private chooseSemester(id: string): void {
    this.pickerMode = '';
    if (id === this.selectedSemesterId) {
      return;
    }
    this.selectedSemesterId = id;
    this.selectedBatchId = '';
    this.typeFilter = 'all';
    this.arrangedFilter = 'all';
    this.reloadDetail();
  }

  private chooseBatch(id: string): void {
    this.pickerMode = '';
    if (id === this.selectedBatchId) {
      return;
    }
    this.selectedBatchId = id;
    this.typeFilter = 'all';
    this.reloadDetail();
  }

  private hasOtherType(): boolean {
    if (this.exams === null) {
      return false;
    }
    for (const e of this.exams) {
      const t = e.examType.trim();
      if (t.length > 0 && t.indexOf('期中') < 0 && t.indexOf('期末') < 0) {
        return true;
      }
    }
    return false;
  }

  private showTypeFilter(): boolean {
    if (this.typeFilter !== 'all') {
      return true;
    }
    if (this.exams === null) {
      return false;
    }
    for (const e of this.exams) {
      if (e.examType.trim().length > 0) {
        return true;
      }
    }
    return false;
  }

  private matchesType(e: AcademicExam): boolean {
    if (this.typeFilter === 'midterm') {
      return e.examType.indexOf('期中') >= 0;
    }
    if (this.typeFilter === 'final') {
      return e.examType.indexOf('期末') >= 0;
    }
    if (this.typeFilter === 'other') {
      const t = e.examType.trim();
      return t.length > 0 && t.indexOf('期中') < 0 && t.indexOf('期末') < 0;
    }
    return true;
  }

  private matchesArranged(e: AcademicExam): boolean {
    if (this.arrangedFilter === 'yes') {
      return e.isScheduled();
    }
    if (this.arrangedFilter === 'no') {
      return !e.isScheduled();
    }
    return true;
  }

  private visibleResult(): ExamVisibleResult {
    const result = new ExamVisibleResult();
    if (this.exams === null) {
      return result;
    }
    const keyword = this.query.trim().toLowerCase();
    const now = new Date();
    const nowMs = now.getTime();
    const cutoff = nowMs + 7 * 24 * 3600 * 1000;
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const scheduled: ExamSchedItem[] = [];
    const undated: ExamVisibleItem[] = [];
    for (let i = 0; i < this.exams.length; i++) {
      const exam = this.exams[i];
      if (!this.matchesType(exam) || !this.matchesArranged(exam)) {
        continue;
      }
      if (keyword.length > 0 &&
        exam.courseName.toLowerCase().indexOf(keyword) < 0 &&
        exam.courseSequence.toLowerCase().indexOf(keyword) < 0) {
        continue;
      }
      const explicit = ExamDateUtil.start(exam, true);
      const start = explicit !== null ? explicit : ExamDateUtil.start(exam, false);
      if (start === null) {
        undated.push(new ExamVisibleItem(exam, 'upcoming', ''));
        continue;
      }
      const end = ExamDateUtil.end(exam, start);
      if (end.getTime() <= nowMs) {
        result.completed.push(exam);
        continue;
      }
      const ongoing = explicit !== null && start.getTime() <= nowMs;
      scheduled.push(new ExamSchedItem(exam, start, ongoing, i));
    }
    scheduled.sort((a: ExamSchedItem, b: ExamSchedItem) => {
      const cmp = a.start.getTime() - b.start.getTime();
      return cmp !== 0 ? cmp : a.index - b.index;
    });
    for (const item of scheduled) {
      if (item.ongoing) {
        result.active.push(new ExamVisibleItem(item.exam, 'ongoing', '进行中'));
      } else if (item.start.getTime() <= cutoff) {
        const startDate = new Date(item.start.getFullYear(), item.start.getMonth(), item.start.getDate());
        const days = Math.round((startDate.getTime() - todayStart) / (24 * 3600 * 1000));
        let badge = '';
        if (days <= 0) {
          badge = '今天';
        } else if (days === 1) {
          badge = '明天';
        } else {
          badge = `${days}天后`;
        }
        result.active.push(new ExamVisibleItem(item.exam, 'week', badge));
      } else {
        result.active.push(new ExamVisibleItem(item.exam, 'upcoming', ''));
      }
    }
    for (const u of undated) {
      result.active.push(u);
    }
    return result;
  }

  private totalVisible(): number {
    if (this.exams === null) {
      return 0;
    }
    const v = this.visibleResult();
    return v.active.length + v.completed.length;
  }

  private resetFilters(): void {
    const batchChanged = this.selectedBatchId.length > 0;
    this.searchOpen = false;
    this.query = '';
    this.typeFilter = 'all';
    this.arrangedFilter = 'all';
    if (batchChanged) {
      this.selectedBatchId = '';
      this.reloadDetail();
    }
  }

  private displayDateTime(e: AcademicExam): string {
    const date = e.examDate.trim();
    const arr = e.arrangement.trim();
    if (date === arr) {
      return date;
    }
    return this.joinText(date, arr);
  }

  private displayLocation(e: AcademicExam): string {
    const loc = cleanScheduleLocation(e.location.trim());
    const seatRaw = e.seat.trim();
    let seat = '';
    if (seatRaw.length > 0 && seatRaw.indexOf('未安排') < 0) {
      seat = `座位 ${cleanScheduleLocation(seatRaw)}`;
    }
    return this.joinText(loc, seat);
  }

  private joinText(a: string, b: string): string {
    const x = a.trim();
    const y = b.trim();
    if (x.length === 0) {
      return y;
    }
    if (y.length === 0) {
      return x;
    }
    return `${x} · ${y}`;
  }

  private detailRows(e: AcademicExam): ExamDetailRow[] {
    const rows: ExamDetailRow[] = [];
    if (e.courseSequence.length > 0) {
      rows.push(new ExamDetailRow('课程序号', e.courseSequence));
    }
    if (e.examType.length > 0) {
      rows.push(new ExamDetailRow('考试类别', e.examType));
    }
    if (e.examDate.length > 0) {
      rows.push(new ExamDetailRow('考试日期', e.examDate));
    }
    if (e.arrangement.length > 0 && e.arrangement.trim() !== e.examDate.trim()) {
      rows.push(new ExamDetailRow('考试安排', e.arrangement));
    }
    if (e.location.length > 0) {
      rows.push(new ExamDetailRow('考试地点', cleanScheduleLocation(e.location)));
    }
    if (e.seat.length > 0 && e.seat.indexOf('未安排') < 0) {
      rows.push(new ExamDetailRow('考场座位号', e.seat));
    }
    if (e.status.length > 0) {
      rows.push(new ExamDetailRow('考试情况', e.status));
    }
    if (e.note.length > 0) {
      rows.push(new ExamDetailRow('其它说明', e.note));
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
      Text('考试安排')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text(this.searchOpen || this.query.length > 0 ? '收起' : '搜索')
        .fontSize(13)
        .fontColor(AppColor.seed)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.searchOpen = !this.searchOpen;
          if (!this.searchOpen) {
            this.query = '';
          }
        })
      if (this.loading && this.exams !== null) {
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
        .margin({ left: 4 })
        .onClick(() => {
          if (this.loading) {
            return;
          }
          if (this.semesters.length === 0 && this.batches.length === 0) {
            this.startLoad();
          } else {
            this.reloadDetail();
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 14, top: 6, bottom: 6 })
  }

  @Builder
  private searchBar() {
    if (this.searchOpen || this.query.length > 0) {
      Row({ space: 8 }) {
        TextInput({ text: this.query, placeholder: '搜索课程名称或课程序号' })
          .fontSize(14)
          .placeholderFont({ size: 14 })
          .placeholderColor(AppColor.textTertiary)
          .height(40)
          .layoutWeight(1)
          .backgroundColor(AppColor.card)
          .borderRadius(12)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.query = value;
          })
        if (this.query.length > 0) {
          Text('清除')
            .fontSize(12)
            .fontColor(AppColor.seed)
            .padding({ left: 6, right: 4, top: 8, bottom: 8 })
            .onClick(() => {
              this.query = '';
            })
        }
      }
      .width('100%')
    }
  }

  @Builder
  private selectorRow() {
    Scroll() {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          Text('学期')
            .fontSize(11)
            .fontColor(AppColor.textTertiary)
          Text(this.selectedSemesterLabel())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.seed)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 210 })
          Text('▾')
            .fontSize(12)
            .fontColor(AppColor.seed)
        }
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(AppColor.card)
        .borderRadius(16)
        .onClick(() => {
          if (this.semesters.length > 0) {
            this.pickerMode = 'semester';
          }
        })

        if (this.activeBatches().length > 0) {
          Row({ space: 4 }) {
            Text('考试批次')
              .fontSize(11)
              .fontColor(AppColor.textTertiary)
            Text(this.batchLabel())
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.selectedBatchId.length > 0 ? AppColor.seed : AppColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 190 })
            Text('▾')
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
          }
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(AppColor.card)
          .borderRadius(16)
          .onClick(() => {
            this.pickerMode = 'batch';
          })
        }
      }
      .padding({ left: 2, right: 2 })
    }
    .width('100%')
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  private filterChipsRow() {
    Scroll() {
      Row({ space: 8 }) {
        if (this.showTypeFilter()) {
          Text('全部')
            .fontSize(12)
            .fontWeight(this.typeFilter === 'all' ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.typeFilter === 'all' ? Color.White : AppColor.textSecondary)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor(this.typeFilter === 'all' ? AppColor.seed : AppColor.card)
            .borderRadius(16)
            .onClick(() => {
              this.typeFilter = 'all';
            })
          Text('期中')
            .fontSize(12)
            .fontWeight(this.typeFilter === 'midterm' ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.typeFilter === 'midterm' ? Color.White : AppColor.textSecondary)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor(this.typeFilter === 'midterm' ? AppColor.seed : AppColor.card)
            .borderRadius(16)
            .onClick(() => {
              this.typeFilter = 'midterm';
            })
          Text('期末')
            .fontSize(12)
            .fontWeight(this.typeFilter === 'final' ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.typeFilter === 'final' ? Color.White : AppColor.textSecondary)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor(this.typeFilter === 'final' ? AppColor.seed : AppColor.card)
            .borderRadius(16)
            .onClick(() => {
              this.typeFilter = 'final';
            })
          if (this.hasOtherType() || this.typeFilter === 'other') {
            Text('其他')
              .fontSize(12)
              .fontWeight(this.typeFilter === 'other' ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.typeFilter === 'other' ? Color.White : AppColor.textSecondary)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .backgroundColor(this.typeFilter === 'other' ? AppColor.seed : AppColor.card)
              .borderRadius(16)
              .onClick(() => {
                this.typeFilter = 'other';
              })
          }
          Column()
            .width(1)
            .height(18)
            .backgroundColor(AppColor.divider)
            .margin({ left: 2, right: 2 })
        }
        Text('全部排期')
          .fontSize(12)
          .fontWeight(this.arrangedFilter === 'all' ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(this.arrangedFilter === 'all' ? Color.White : AppColor.textSecondary)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.arrangedFilter === 'all' ? AppColor.seed : AppColor.card)
          .borderRadius(16)
          .onClick(() => {
            this.arrangedFilter = 'all';
          })
        Text('已安排')
          .fontSize(12)
          .fontWeight(this.arrangedFilter === 'yes' ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(this.arrangedFilter === 'yes' ? Color.White : AppColor.textSecondary)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.arrangedFilter === 'yes' ? AppColor.seed : AppColor.card)
          .borderRadius(16)
          .onClick(() => {
            this.arrangedFilter = 'yes';
          })
        Text('未安排')
          .fontSize(12)
          .fontWeight(this.arrangedFilter === 'no' ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(this.arrangedFilter === 'no' ? Color.White : AppColor.textSecondary)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.arrangedFilter === 'no' ? AppColor.seed : AppColor.card)
          .borderRadius(16)
          .onClick(() => {
            this.arrangedFilter = 'no';
          })
      }
      .padding({ left: 2, right: 2 })
    }
    .width('100%')
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  private loadingState() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(44)
        .height(44)
        .color(AppColor.seed)
      Text('正在读取考试安排…')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
      Text('正在通过教务系统获取你的考试信息，通常需要 3~10 秒。')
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
      Text('考试安排加载失败')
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
  private examCard(item: ExamVisibleItem) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(item.exam.courseName.length > 0 ? item.exam.courseName : item.exam.courseSequence)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(item.urgency === 'completed' ? AppColor.textSecondary : AppColor.text)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (item.badge.length > 0) {
          Text(item.badge)
            .fontSize(10.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .backgroundColor(item.urgency === 'ongoing' ? AppColor.seed : AppColor.warning)
            .borderRadius(6)
        }
      }
      .width('100%')

      if (this.displayDateTime(item.exam).length > 0) {
        Row({ space: 6 }) {
          Text('◷')
            .fontSize(13)
            .fontColor(item.urgency === 'ongoing' ? AppColor.seedDark : AppColor.textSecondary)
          Text(this.displayDateTime(item.exam))
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(item.urgency === 'completed' ? AppColor.textSecondary : AppColor.text)
            .layoutWeight(1)
        }
        .width('100%')
      }

      if (this.displayLocation(item.exam).length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.map'))
            .fontSize(13)
            .fontColor([item.urgency === 'ongoing' ? AppColor.seedDark : AppColor.textSecondary])
          Text(this.displayLocation(item.exam))
            .fontSize(13)
            .fontColor(item.urgency === 'completed' ? AppColor.textSecondary : AppColor.text)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
      }

      if (this.joinText(item.exam.examType,
        item.exam.status.trim() === '正常' ? '' : item.exam.status).length > 0) {
        Text(this.joinText(item.exam.examType,
          item.exam.status.trim() === '正常' ? '' : item.exam.status))
          .fontSize(11.5)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }

      if (item.exam.note.length > 0) {
        Text(item.exam.note)
          .fontSize(11.5)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 13, bottom: 13 })
    .backgroundColor(item.urgency === 'ongoing' ? AppColor.brandLight :
      (item.urgency === 'week' ? '#FFF6E8' :
        (item.urgency === 'completed' ? AppColor.surfaceVariant : AppColor.card)))
    .borderRadius(16)
    .onClick(() => {
      this.sheetExam = item.exam;
    })
  }

  @Builder
  private examsContent() {
    if (this.exams === null) {
      Column() {
        if (this.loading) {
          this.loadingState()
        } else {
          this.errorState()
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12 })
    } else {
      Scroll() {
        Column({ space: 10 }) {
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
                  this.reloadDetail();
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor('#FFEBEE')
            .borderRadius(12)
          }

          this.selectorRow()
          this.filterChipsRow()

          if (this.exams.length === 0) {
            Column({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(28)
                .fontColor([AppColor.textTertiary])
              Text(this.isDefaultSemester() ? '本学期暂无考试安排' : '该学期暂无考试安排')
                .fontSize(14)
                .fontColor(AppColor.textSecondary)
            }
            .width('100%')
            .padding({ top: 44, bottom: 44 })
            .backgroundColor(AppColor.card)
            .borderRadius(20)
          } else if (this.totalVisible() === 0) {
            Column({ space: 10 }) {
              Text('没有符合筛选条件的考试')
                .fontSize(14)
                .fontColor(AppColor.textSecondary)
              Button('重置筛选')
                .fontSize(13)
                .height(36)
                .backgroundColor(AppColor.brandLight)
                .fontColor(AppColor.seed)
                .onClick(() => {
                  this.resetFilters();
                })
            }
            .width('100%')
            .padding({ top: 40, bottom: 40 })
            .backgroundColor(AppColor.card)
            .borderRadius(20)
          } else {
            Text(`${this.totalVisible()} 场考试`)
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
              .width('100%')
              .padding({ left: 4, top: 2 })
            ForEach(this.visibleResult().active, (item: ExamVisibleItem, index: number) => {
              this.examCard(item)
            }, (item: ExamVisibleItem, index: number) =>
              `${this.dataRevision}|${this.typeFilter}|${this.arrangedFilter}|${this.query}|a|${index}|${item.exam.courseSequence}|${item.exam.examType}|${item.exam.examDate}`)
            if (this.visibleResult().completed.length > 0) {
              if (this.visibleResult().active.length > 0) {
                Text('已结束')
                  .fontSize(12)
                  .fontColor(AppColor.textTertiary)
                  .width('100%')
                  .padding({ left: 4, top: 10, bottom: 2 })
              }
              ForEach(this.visibleResult().completed, (exam: AcademicExam, index: number) => {
                this.examCard(new ExamVisibleItem(exam, 'completed', ''))
              }, (exam: AcademicExam, index: number) =>
                `${this.dataRevision}|${this.typeFilter}|${this.arrangedFilter}|${this.query}|c|${index}|${exam.courseSequence}|${exam.examType}|${exam.examDate}`)
            }
          }
          Blank().height(40)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 8 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  private semesterPicker() {
    if (this.pickerMode === 'semester') {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.pickerMode = '';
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
                this.pickerMode = '';
              })
          }
          .width('100%')
          Scroll() {
            Column({ space: 6 }) {
              ForEach(this.semesters, (s: ExamSemesterOption) => {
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
              }, (s: ExamSemesterOption) => s.id)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 430 })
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
  private batchPicker() {
    if (this.pickerMode === 'batch') {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.pickerMode = '';
          })
        Column({ space: 10 }) {
          Row() {
            Text('考试批次')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text('✕')
              .fontSize(15)
              .fontColor(AppColor.textTertiary)
              .padding(6)
              .onClick(() => {
                this.pickerMode = '';
              })
          }
          .width('100%')
          Scroll() {
            Column({ space: 6 }) {
              Row() {
                Text('全部批次')
                  .fontSize(14)
                  .fontWeight(this.selectedBatchId.length === 0 ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.selectedBatchId.length === 0 ? AppColor.seed : AppColor.text)
                  .layoutWeight(1)
                if (this.selectedBatchId.length === 0) {
                  Text('✓')
                    .fontSize(14)
                    .fontColor(AppColor.seed)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 12, bottom: 12 })
              .backgroundColor(this.selectedBatchId.length === 0 ? AppColor.brandLight : AppColor.surfaceVariant)
              .borderRadius(12)
              .onClick(() => {
                this.chooseBatch('');
              })
              ForEach(this.selectableBatches(), (b: ExamBatchOption) => {
                Row() {
                  Text(b.label.length > 0 ? b.label : b.id)
                    .fontSize(14)
                    .fontWeight(b.id === this.selectedBatchId ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(b.id === this.selectedBatchId ? AppColor.seed : AppColor.text)
                    .layoutWeight(1)
                  if (b.id === this.selectedBatchId) {
                    Text('✓')
                      .fontSize(14)
                      .fontColor(AppColor.seed)
                  }
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 12, bottom: 12 })
                .backgroundColor(b.id === this.selectedBatchId ? AppColor.brandLight : AppColor.surfaceVariant)
                .borderRadius(12)
                .onClick(() => {
                  this.chooseBatch(b.id);
                })
              }, (b: ExamBatchOption) => b.id)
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
  private examDetailSheet() {
    if (this.sheetExam !== null) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.sheetExam = null;
          })
        Column({ space: 12 }) {
          Row() {
            Column({ space: 3 }) {
              Text(this.sheetExam.courseName.length > 0 ? this.sheetExam.courseName : '考试安排')
                .fontSize(19)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.text)
              if (this.sheetExam.courseSequence.length > 0) {
                Text(this.sheetExam.courseSequence)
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
                this.sheetExam = null;
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            Text(this.sheetExam.isScheduled() ? '已安排' : '未安排')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.sheetExam.isScheduled() ? AppColor.seed : AppColor.textTertiary)
              .borderRadius(8)
            if (this.sheetExam.examType.length > 0) {
              Text(this.sheetExam.examType)
                .fontSize(11.5)
                .fontColor(AppColor.seedDark)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .backgroundColor(AppColor.brandLight)
                .borderRadius(8)
            }
          }
          .width('100%')

          Scroll() {
            Column({ space: 9 }) {
              ForEach(this.detailRows(this.sheetExam), (row: ExamDetailRow) => {
                Row({ space: 10 }) {
                  Text(row.label)
                    .fontSize(12)
                    .fontColor(AppColor.textTertiary)
                    .width(80)
                  Text(row.value)
                    .fontSize(13.5)
                    .fontColor(AppColor.text)
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }, (row: ExamDetailRow) => row.label)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColor.surfaceVariant)
            .borderRadius(14)
          }
          .width('100%')
          .constraintSize({ maxHeight: 360 })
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
          this.onPageEnd(e.url);
        })
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.headerBar()
        Column({ space: 8 }) {
          this.searchBar()
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
        this.examsContent()
      }
      .width('100%')
      .height('100%')

      this.semesterPicker()
      this.batchPicker()
      this.examDetailSheet()
      this.importerWeb()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}