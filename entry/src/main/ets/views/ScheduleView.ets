import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction, router } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import { AppColor, AppTheme } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import { PersonalSchedule, ScheduleEntry, SemesterOption, cleanScheduleLocation } from '../model/Schedule';
import { ScheduleAppearance, ScheduleCellColor } from '../model/ScheduleAppearance';
import { ScheduleAppearanceStore } from '../services/ScheduleAppearanceStore';
import { ScheduleParser } from '../services/ScheduleParser';
import { ScheduleStore } from '../services/ScheduleStore';
import { CourseReminderService } from '../services/CourseReminderService';
import { CalendarDateUtil } from '../model/Calendar';
import {
  OPEN_COURSE_TABLE_SCRIPT,
  INSTALL_SUBMIT_GUARD_SCRIPT,
  PAGE_READY_SCRIPT,
  SEMESTER_CONTEXT_SCRIPT,
  buildSelectScheduleScript,
  TABLE0_READY_SCRIPT,
  TABLE0_SCRIPT
} from '../services/ScheduleScripts';

const TAG: string = 'MyCHU';
const EAMS_HOME: string = 'http://bkjw.chd.edu.cn/eams/home.action';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';
const PERIOD_START: string[] = ['08:30', '09:20', '10:25', '11:15', '14:00', '14:50', '15:55', '16:45', '19:00', '19:50', '20:40'];
const PERIOD_END: string[] = ['09:15', '10:05', '11:10', '12:00', '14:45', '15:35', '16:40', '17:30', '19:45', '20:35', '21:25'];
const WEEKDAY_NAMES: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

const BLOCK_COUNT: number = 15;

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

class SemesterContext {
  semesterId: string = '';
  semesterLabel: string = '';
  semesters: SemesterOption[] = [];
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

function parseSemesterContext(raw: string): SemesterContext | null {
  const text = unwrapJsResult(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const ctx = new SemesterContext();
    const sid = obj['semesterId'];
    ctx.semesterId = sid === undefined || sid === null ? '' : `${sid as Object}`.trim();
    const lbl = obj['semesterLabel'];
    ctx.semesterLabel = lbl === undefined || lbl === null ? '' : `${lbl as Object}`.trim();
    const rawSemesters = obj['semesters'];
    if (Array.isArray(rawSemesters)) {
      const list = rawSemesters as Object[];
      for (const item of list) {
        const opt = buildSemesterOption(item);
        if (opt !== null) {
          ctx.semesters.push(opt);
        }
      }
    } else if (rawSemesters !== null && rawSemesters !== undefined && typeof rawSemesters === 'object') {
      const grouped = rawSemesters as Record<string, Object>;
      for (const key of Object.keys(grouped)) {
        const group = grouped[key];
        if (Array.isArray(group)) {
          for (const item of group as Object[]) {
            const opt = buildSemesterOption(item);
            if (opt !== null) {
              ctx.semesters.push(opt);
            }
          }
        }
      }
    }
    if (ctx.semesterId.length === 0 && ctx.semesterLabel.length === 0 && ctx.semesters.length === 0) {
      return null;
    }
    return ctx;
  } catch (e) {
    return null;
  }
}

function buildSemesterOption(raw: Object): SemesterOption | null {
  if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const data = raw as Record<string, Object>;
  const idObj = data['id'];
  const id = idObj === undefined || idObj === null ? '' : `${idObj as Object}`.trim();
  if (id.length === 0) {
    return null;
  }
  let label = '';
  const labelObj = data['label'];
  if (labelObj !== undefined && labelObj !== null) {
    label = `${labelObj as Object}`.trim();
  }
  if (label.length === 0) {
    const sy = data['schoolYear'];
    const nm = data['name'];
    const schoolYear = sy === undefined || sy === null ? '' : `${sy as Object}`.trim();
    const name = nm === undefined || nm === null ? '' : `${nm as Object}`.trim();
    label = schoolYear.length === 0 || name.length === 0 ? schoolYear + name : `${schoolYear}学年第${name}学期`;
  }
  const selected = data['selected'] === true;
  return new SemesterOption(id, label, selected);
}

function courseColorIndex(name: string): number {
  let h = 0;
  for (let i = 0; i < name.length; i++) {
    h = (h * 31 + name.charCodeAt(i)) & 0x7fffffff;
  }
  return h % BLOCK_COUNT;
}

function semesterRank(label: string): number {
  const ym = /(\d{4})/.exec(label);
  const year = ym !== null && ym.length > 1 ? parseInt(ym[1], 10) : 0;
  let term = 0;
  const tm = /第?\s*(\d+)\s*学期/.exec(label);
  if (tm !== null && tm.length > 1) {
    term = parseInt(tm[1], 10);
  } else if (label.indexOf('秋') >= 0) {
    term = 1;
  } else if (label.indexOf('春') >= 0) {
    term = 2;
  }
  return year * 10 + term;
}

function sortSemestersNewestFirst(options: SemesterOption[]): SemesterOption[] {
  const list = options.slice();
  list.sort((a: SemesterOption, b: SemesterOption) => {
    const ra = semesterRank(a.label);
    const rb = semesterRank(b.label);
    if (ra !== rb) {
      return rb - ra;
    }
    const cmp = b.label.localeCompare(a.label);
    if (cmp !== 0) {
      return cmp;
    }
    return b.id.localeCompare(a.id);
  });
  return list;
}

@Component
export struct ScheduleView {
  @StorageLink('isLoggedIn') isLoggedIn: boolean = false;
  @StorageLink('scheduleRevision') @Watch('onScheduleChanged') scheduleRevision: number = 0;
  @StorageLink('scheduleAppearanceRevision') @Watch('onAppearanceChanged') appearanceRevision: number = 0;
  @State appearance: ScheduleAppearance = new ScheduleAppearance();
  @State schedule: PersonalSchedule | null = null;
  @State semesters: SemesterOption[] = [];
  @State selectedWeek: number = 1;
  @State swipeOffsetX: number = 0;
  @State swipeOpacity: number = 1;
  /** 防止一次滑动手势被重复派发而多跳一周 */
  private lastSwipeAt: number = 0;
  /** 周切换滑入/滑出动画进行中，避免重复触发 */
  private swipeAnimating: boolean = false;
  @State importing: boolean = false;
  @State importMessage: string = '';
  @State errorMessage: string = '';
  @State showImporter: boolean = false;
  @State sheetEntry: ScheduleEntry | null = null;
  @State showSemesterPicker: boolean = false;
  @State showEditMenu: boolean = false;
  @State gridWidth: number = 0;
  @State maxPeriod: number = 11;
  private importerCtl: webview.WebviewController = new webview.WebviewController();
  private weekScroller: Scroller = new Scroller();
  private importGen: number = 0;
  private driveGen: number = -1;
  private pendingSemesterId: string = '';
  private rowHeight: number = 58;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.appearance = ScheduleAppearanceStore.load();
    this.rowHeight = this.appearance.style.cellHeight;
    this.schedule = ScheduleStore.loadSchedule();
    this.semesters = sortSemestersNewestFirst(ScheduleStore.loadSemesters());
    this.selectedWeek = ScheduleStore.getSelectedWeek();
    if (this.schedule !== null) {
      this.normalizeViewState();
      this.selectedWeek = this.preferredWeek(false, '', 0);
      ScheduleStore.setSelectedWeek(this.selectedWeek);
      this.scrollWeekChip(this.selectedWeek, false);
    } else if (this.isLoggedIn) {
      this.startImport('');
    }
  }

  private onAppearanceChanged(): void {
    this.appearance = ScheduleAppearanceStore.load();
    this.rowHeight = this.appearance.style.cellHeight;
  }

  private onScheduleChanged(): void {
    const next = ScheduleStore.loadSchedule();
    if (next === null) {
      return;
    }
    this.schedule = next;
    this.selectedWeek = Math.max(1, Math.min(next.maxWeek, this.selectedWeek));
    this.normalizeViewState();
    if (this.sheetEntry !== null) {
      this.sheetEntry = null;
    }
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 1800 });
  }

  private openAppearance(): void {
    router.pushUrl({ url: 'pages/ScheduleAppearancePage' });
  }

  private openEditor(entry: ScheduleEntry | null): void {
    const s = this.schedule;
    const params: Record<string, Object> = {};
    params['maxWeek'] = s !== null ? s.maxWeek : 26;
    if (entry !== null) {
      params['entryJson'] = JSON.stringify(entry.toJson());
    }
    this.showEditMenu = false;
    this.sheetEntry = null;
    router.pushUrl({ url: 'pages/ScheduleEditPage', params: params });
  }

  private confirmDeleteEntry(entry: ScheduleEntry): void {
    const isLocal = ScheduleStore.isLocalEntry(entry);
    AlertDialog.show({
      title: '删除这门课程？',
      message: isLocal ? '这会从你的个人课表中移除这门手动添加的课程。' : '删除只影响你的个人课表，之后可以通过“恢复教务课表”找回。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: AppColor.error,
        action: () => {
          const ok = ScheduleStore.deleteUserEntry(entry);
          if (ok) {
            this.sheetEntry = null;
            CourseReminderService.refresh();
            this.toast('已删除课程');
          } else {
            this.toast('删除失败，请重试');
          }
        }
      }
    });
  }

  private confirmRestoreOfficial(): void {
    this.showEditMenu = false;
    AlertDialog.show({
      title: '恢复教务课表',
      message: '将恢复被隐藏和修改的教务课程；手动添加的课程会保留。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '恢复',
        fontColor: AppColor.seed,
        action: () => {
          const s = this.schedule;
          if (s !== null) {
            ScheduleStore.restoreOfficial(s);
            CourseReminderService.refresh();
            this.toast('已恢复教务课表');
          }
        }
      }
    });
  }

  private confirmClearAdded(): void {
    this.showEditMenu = false;
    AlertDialog.show({
      title: '清空手动添加',
      message: '将移除所有手动添加的课程；教务课程及其修改、隐藏状态保持不变。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: AppColor.error,
        action: () => {
          const s = this.schedule;
          if (s !== null) {
            ScheduleStore.clearAddedCourses(s);
            CourseReminderService.refresh();
            this.toast('已清空手动添加的课程');
          }
        }
      }
    });
  }

  private backgroundImageSource(): string {
    if (!this.appearance.hasBackgroundImage()) {
      return '';
    }
    try {
      return fileUri.getUriFromPath(this.appearance.backgroundImage);
    } catch (e) {
      return '';
    }
  }

  private visibleDays(): number[] {
    return this.appearance.visibleWeekdays();
  }

  private dayColumnWidth(): number {
    const count = this.visibleDays().length;
    if (this.gridWidth <= 40 || count <= 0) {
      return 44;
    }
    return (this.gridWidth - 40) / count;
  }

  private gridEntries(): ScheduleEntry[] {
    const s = this.schedule;
    if (s === null) {
      return [];
    }
    const days = this.visibleDays();
    const out: ScheduleEntry[] = [];
    for (const e of s.entries) {
      if (days.indexOf(e.weekday) < 0) {
        continue;
      }
      if (e.isVisibleInWeek(this.selectedWeek)) {
        out.push(e);
      } else if (this.appearance.style.showNonCurrent) {
        out.push(e);
      }
    }
    return out;
  }

  private isNonCurrentEntry(entry: ScheduleEntry): boolean {
    return !entry.isVisibleInWeek(this.selectedWeek);
  }

  private entryColors(entry: ScheduleEntry): ScheduleCellColor {
    return this.appearance.cellColors(courseColorIndex(entry.displayName()), this.isNonCurrentEntry(entry));
  }

  private dayOffset(entry: ScheduleEntry): number {
    const idx = this.visibleDays().indexOf(entry.weekday);
    return idx >= 0 ? idx : 0;
  }

  private normalizeViewState(): void {
    const s = this.schedule;
    if (s === null) {
      return;
    }
    if (this.selectedWeek < 1 || this.selectedWeek > s.maxWeek) {
      this.selectedWeek = 1;
    }
    let mp = 11;
    for (const e of s.entries) {
      if (e.endPeriod > mp) {
        mp = e.endPeriod;
      }
    }
    this.maxPeriod = mp;
    if (this.semesters.length === 0 && s.semesterLabel.length > 0) {
      this.semesters = [new SemesterOption(s.semesterId, s.semesterLabel, true)];
    }
  }

  private async startImport(semesterId: string): Promise<void> {
    if (!this.isLoggedIn) {
      this.errorMessage = '请先登录统一身份认证，再导入课表。';
      return;
    }
    this.importing = true;
    this.importMessage = '正在确认登录状态…';
    this.errorMessage = '';
    this.sheetEntry = null;
    this.showSemesterPicker = false;
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.importing = false;
      this.importMessage = '';
      this.errorMessage = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    this.importGen++;
    const gen = this.importGen;
    this.pendingSemesterId = semesterId;
    this.importing = true;
    this.importMessage = '正在连接教务系统…';
    this.driveGen = -1;
    this.importerCtl = new webview.WebviewController();
    this.showImporter = true;
    hilog.info(0x0000, TAG, 'sched import start gen=%{public}d semester=%{public}s', gen, semesterId);
  }

  private async recoverImportAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    const res = await this.authGuard.recover(() => {
      this.driveGen = -1;
      this.importGen++;
      this.importing = true;
      this.importMessage = '正在连接教务系统…';
      this.errorMessage = '';
      try {
        this.importerCtl.loadUrl(EAMS_HOME);
      } catch (e) {
        this.importerCtl = new webview.WebviewController();
        this.showImporter = true;
      }
    });
    if (!res.ok) {
      this.failImport(this.importGen, res.message);
      this.authGuard.promptIfNeeded(res);
    }
  }

  private failImport(gen: number, message: string): void {
    if (gen !== this.importGen) {
      return;
    }
    this.importGen++;
    this.importing = false;
    this.showImporter = false;
    this.importMessage = '';
    this.errorMessage = message;
    hilog.info(0x0000, TAG, 'sched import fail: %{public}s', message);
  }

  private finishImport(gen: number, schedule: PersonalSchedule, semesters: SemesterOption[]): void {
    if (gen !== this.importGen) {
      return;
    }
    const prev = this.schedule;
    const prevSemesterId = prev !== null ? prev.semesterId : '';
    const prevWeek = this.selectedWeek;
    this.importGen++;
    this.schedule = schedule;
    if (semesters.length > 0) {
      this.semesters = sortSemestersNewestFirst(semesters);
      ScheduleStore.saveSemesters(this.semesters);
    }
    ScheduleStore.saveSchedule(schedule);
    ScheduleStore.setSelectedSemesterId(schedule.semesterId);
    this.normalizeViewState();
    this.selectedWeek = this.preferredWeek(true, prevSemesterId, prevWeek);
    ScheduleStore.setSelectedWeek(this.selectedWeek);
    this.scrollWeekChip(this.selectedWeek, false);
    this.importing = false;
    this.importMessage = '';
    this.errorMessage = '';
    this.showImporter = false;
    CourseReminderService.refresh();
    hilog.info(0x0000, TAG, 'sched import ok entries=%{public}d maxWeek=%{public}d label=%{public}s',
      schedule.entries.length, schedule.maxWeek, schedule.semesterLabel);
  }

  private async evalJs(script: string): Promise<string> {
    try {
      return await this.importerCtl.runJavaScript(script);
    } catch (e) {
      return '';
    }
  }

  private onImporterPageEnd(url: string): void {
    hilog.info(0x0000, TAG, 'sched web end url=%{public}s', url);
    if (AuthService.isLoginRedirectUrl(url)) {
      this.recoverImportAuth();
      return;
    }
    if (url.indexOf('bkjw.chd.edu.cn') >= 0 && url.indexOf('home.action') >= 0) {
      this.authGuard.markHealthy();
      if (this.driveGen === this.importGen) {
        return;
      }
      this.driveGen = this.importGen;
      const gen = this.importGen;
      const requested = this.pendingSemesterId;
      this.driveImport(gen, requested);
    }
  }

  private async driveImport(gen: number, requestedSemester: string): Promise<void> {
    const deadline = Date.now() + 35000;
    let navigationRequested = false;
    let submitGuardInstalled = false;
    let tableQuerySubmitted = false;
    let tableQueryAt = 0;
    let contextSeenAt = 0;
    let semesters: SemesterOption[] = [];
    let lastError = '';
    let loggedOpen = false;
    let loggedContext = false;
    let loggedReady = false;
    try {
      while (Date.now() < deadline && gen === this.importGen) {
        if (!navigationRequested) {
          const r = await this.evalJs(OPEN_COURSE_TABLE_SCRIPT);
          navigationRequested = r.trim() === 'true';
          if (!loggedOpen) {
            loggedOpen = true;
            hilog.info(0x0000, TAG, 'sched open result=%{public}s', r);
          }
        }
        let ctx: SemesterContext | null = null;
        const rawCtx = await this.evalJs(SEMESTER_CONTEXT_SCRIPT);
        ctx = parseSemesterContext(rawCtx);
        if (ctx !== null && ctx.semesters.length > 0) {
          semesters = ctx.semesters;
        }
        if (ctx === null) {
          await sleep(280);
          continue;
        }
        if (!loggedContext) {
          loggedContext = true;
          hilog.info(0x0000, TAG, 'sched ctx sid=%{public}s label=%{public}s options=%{public}d',
            ctx.semesterId, ctx.semesterLabel, ctx.semesters.length);
        }
        if (contextSeenAt === 0) {
          contextSeenAt = Date.now();
          this.importMessage = '正在打开「我的课表」…';
        }
        if (!submitGuardInstalled) {
          submitGuardInstalled = true;
          await this.evalJs(INSTALL_SUBMIT_GUARD_SCRIPT);
        }
        const readyRaw = await this.evalJs(PAGE_READY_SCRIPT);
        const ready = readyRaw.trim() === 'true';
        if (!loggedReady && ready) {
          loggedReady = true;
          hilog.info(0x0000, TAG, 'sched page ready');
        }
        if (!ready || Date.now() - contextSeenAt < 1200) {
          await sleep(280);
          continue;
        }
        if (!tableQuerySubmitted) {
          const target = requestedSemester.length > 0 ? requestedSemester : ctx.semesterId;
          if (target.length === 0) {
            await sleep(280);
            continue;
          }
          const res = await this.evalJs(buildSelectScheduleScript(target));
          tableQuerySubmitted = res.trim() === 'true';
          if (tableQuerySubmitted) {
            tableQueryAt = Date.now();
            this.importMessage = '正在获取课表数据…';
            hilog.info(0x0000, TAG, 'sched select submitted target=%{public}s', target);
          }
          await sleep(280);
          continue;
        }
        if (tableQueryAt > 0 && Date.now() - tableQueryAt < 500) {
          await sleep(280);
          continue;
        }
        const readyTable = await this.evalJs(TABLE0_READY_SCRIPT);
        if (readyTable.trim() !== 'true') {
          await sleep(280);
          continue;
        }
        const rawTable = await this.evalJs(TABLE0_SCRIPT);
        const source = unwrapJsResult(rawTable);
        if (source === null || source.trim().length === 0) {
          await sleep(280);
          continue;
        }
        try {
          const resolvedSemesterId = requestedSemester.length > 0 ? requestedSemester : ctx.semesterId;
          let optionLabel = '';
          for (const s of semesters) {
            if (s.id === resolvedSemesterId) {
              optionLabel = s.label;
              break;
            }
          }
          const label = requestedSemester.length > 0 && optionLabel.length > 0
            ? optionLabel
            : (ctx.semesterLabel.length > 0 ? ctx.semesterLabel : optionLabel);
          const schedule = ScheduleParser.parse(source, resolvedSemesterId, label);
          hilog.info(0x0000, TAG, 'sched table0 parsed sourceLen=%{public}d entries=%{public}d',
            source.length, schedule.entries.length);
          this.finishImport(gen, schedule, semesters);
          return;
        } catch (e) {
          lastError = `${e}`;
          hilog.info(0x0000, TAG, 'sched parse err %{public}s', lastError);
          await sleep(280);
        }
      }
      if (gen === this.importGen) {
        if (!navigationRequested) {
          this.failImport(gen, '教务系统首页未找到「我的课表」入口，请稍后重试。');
        } else {
          this.failImport(gen, lastError.length > 0 ? `课表数据解析失败：${lastError}` : '教务系统课表加载超时，请稍后重试。');
        }
      }
    } catch (e) {
      this.failImport(gen, `课表导入异常：${e}`);
    }
  }

  private selectSemester(sem: SemesterOption): void {
    this.showSemesterPicker = false;
    this.startImport(sem.id);
  }

  /** 显示哪一周：优先当前教学周（需已缓存校历），当天手动选过周则尊重手动选择。 */
  private preferredWeek(afterImport: boolean, prevSemesterId: string, prevWeek: number): number {
    const s = this.schedule;
    if (s === null) {
      return 1;
    }
    const today = CalendarDateUtil.todayKey();
    const manualToday = ScheduleStore.getManualWeekDay() === today;
    const sameSemester = afterImport && prevSemesterId === s.semesterId;
    if (sameSemester) {
      if (manualToday && prevWeek >= 1 && prevWeek <= s.maxWeek) {
        return prevWeek;
      }
    } else if (!afterImport && manualToday) {
      const saved = ScheduleStore.getSelectedWeek();
      if (saved >= 1 && saved <= s.maxWeek) {
        return saved;
      }
    }
    const auto = ScheduleStore.currentTeachingWeekFor(s);
    if (auto > 0) {
      return auto;
    }
    const saved = ScheduleStore.getSelectedWeek();
    return saved >= 1 && saved <= s.maxWeek ? saved : 1;
  }

  private applyWeekSelection(week: number, resetManual: boolean): void {
    this.selectedWeek = week;
    ScheduleStore.setSelectedWeek(week);
    ScheduleStore.setManualWeekDay(resetManual ? '' : CalendarDateUtil.todayKey());
    ScheduleStore.notifyChanged();
    this.scrollWeekChip(week, true);
  }

  private selectWeek(week: number): void {
    if (this.schedule === null) {
      return;
    }
    if (week < 1 || week > this.schedule.maxWeek || week === this.selectedWeek) {
      return;
    }
    const direction = week > this.selectedWeek ? 1 : -1;
    this.animateWeekSwitch(week, direction, false);
  }

  /**
   * 周切换动画：当前周先向滑动方向滑出并淡出，数据换到新一周后再从反方向滑入，
   * 避免直接替换网格内容造成生硬的跳变。
   */
  private animateWeekSwitch(target: number, direction: number, resetManual: boolean = false): void {
    if (this.schedule === null) {
      return;
    }
    if (target < 1 || target > this.schedule.maxWeek || target === this.selectedWeek) {
      return;
    }
    if (this.swipeAnimating) {
      return;
    }
    this.swipeAnimating = true;
    const shift = 88 * (direction >= 0 ? 1 : -1);
    animateTo({
      duration: 130,
      curve: Curve.EaseIn,
      onFinish: () => {
        this.applyWeekSelection(target, resetManual);
        // 新一周先停在对侧，再滑回原位
        this.swipeOffsetX = shift;
        this.swipeOpacity = 0.2;
        setTimeout(() => {
          animateTo({
            duration: 230,
            curve: Curve.EaseOut,
            onFinish: () => {
              this.swipeAnimating = false;
            }
          }, () => {
            this.swipeOffsetX = 0;
            this.swipeOpacity = 1;
          });
        }, 16);
      }
    }, () => {
      this.swipeOffsetX = -shift;
      this.swipeOpacity = 0.2;
    });
  }

  private swipeWeek(delta: number): void {
    const now = Date.now();
    if (now - this.lastSwipeAt < 300) {
      return;
    }
    this.lastSwipeAt = now;
    const s = this.schedule;
    if (s === null) {
      return;
    }
    const target = this.selectedWeek + delta;
    if (target < 1) {
      this.toast('已经是第 1 周');
      return;
    }
    if (target > s.maxWeek) {
      this.toast(`已经是最后一周（第 ${s.maxWeek} 周）`);
      return;
    }
    this.animateWeekSwitch(target, delta, false);
  }

  private scrollWeekChip(week: number, smooth: boolean): void {
    if (week < 1) {
      return;
    }
    setTimeout(() => {
      try {
        this.weekScroller.scrollToIndex(week - 1, smooth, ScrollAlign.CENTER);
      } catch (e) {
        // 列表尚未挂载时忽略
      }
    }, 220);
  }

  private currentTeachingWeek(): number {
    const s = this.schedule;
    if (s === null) {
      return 0;
    }
    return ScheduleStore.currentTeachingWeekFor(s);
  }

  private backToCurrentWeek(): void {
    const auto = this.currentTeachingWeek();
    if (auto > 0 && auto !== this.selectedWeek) {
      this.animateWeekSwitch(auto, auto > this.selectedWeek ? 1 : -1, true);
    }
  }

  private currentWeekEntries(): ScheduleEntry[] {
    const s = this.schedule;
    if (s === null) {
      return [];
    }
    return s.entriesForWeek(this.selectedWeek);
  }

  private periodTime(period: number): string {
    if (period < 1 || period > PERIOD_START.length) {
      return '';
    }
    return `${PERIOD_START[period - 1]}-${PERIOD_END[period - 1]}`;
  }

  private fetchedText(): string {
    const s = this.schedule;
    if (s === null || s.fetchedAt.length === 0) {
      return '';
    }
    const d = new Date(s.fetchedAt);
    if (isNaN(d.getTime())) {
      return '';
    }
    const hh = `${d.getHours()}`.padStart(2, '0');
    const mm = `${d.getMinutes()}`.padStart(2, '0');
    return `${d.getMonth() + 1}月${d.getDate()}日 ${hh}:${mm} 更新`;
  }

  private semesterLabel(): string {
    const s = this.schedule;
    if (s === null) {
      return '';
    }
    return s.semesterLabel.length > 0 ? s.semesterLabel : '当前学期';
  }

  private courseCount(): number {
    const s = this.schedule;
    if (s === null) {
      return 0;
    }
    const names: Set<string> = new Set<string>();
    for (const e of s.entries) {
      names.add(e.displayName());
    }
    return names.size;
  }

  private entryTimeText(e: ScheduleEntry): string {
    const day = e.weekday >= 1 && e.weekday <= 7 ? WEEKDAY_NAMES[e.weekday - 1] : '';
    const start = PERIOD_START[Math.max(0, Math.min(PERIOD_START.length - 1, e.startPeriod - 1))];
    const end = PERIOD_END[Math.max(0, Math.min(PERIOD_END.length - 1, e.endPeriod - 1))];
    const range = e.startPeriod === e.endPeriod ? `第${e.startPeriod}节` : `第${e.startPeriod}-${e.endPeriod}节`;
    return `${day} ${range} ${start}-${end}`;
  }

  private cleanLoc(e: ScheduleEntry): string {
    const loc = cleanScheduleLocation(e.location);
    if (loc.length > 0) {
      return `@${loc}`;
    }
    return e.teacher;
  }

  @Builder
  private loadingCard() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(44)
        .height(44)
        .color(AppColor.seed)
      Text(this.importMessage.length > 0 ? this.importMessage : '正在导入课表…')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
      Text('正在通过教务系统读取你的课表，首次导入约需 5~20 秒。')
        .fontSize(12)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 40, bottom: 40, left: 24, right: 24 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private emptyState() {
    Column({ space: 12 }) {
      Text('还没有课表')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Text('登录统一身份认证后，可一键从教务系统导入本学期课表。')
        .fontSize(13)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(20)
      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(12)
          .fontColor(AppColor.error)
          .textAlign(TextAlign.Center)
          .lineHeight(18)
      }
      if (this.isLoggedIn) {
        Button('从教务导入课表')
          .fontSize(14)
          .height(40)
          .backgroundColor(AppColor.seed)
          .onClick(() => {
            this.startImport('');
          })
      } else {
        Text('请先到「我的」页登录统一身份认证')
          .fontSize(13)
          .fontColor(AppColor.seed)
      }
    }
    .width('100%')
    .padding({ top: 36, bottom: 36, left: 22, right: 22 })
    .backgroundColor(AppColor.card)
    .borderRadius(20)
  }

  @Builder
  private header() {
    Column({ space: 4 }) {
      Row() {
        Column({ space: 2 }) {
          Text('我的课表')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Text(`${this.courseCount()} 门课程 · ${this.fetchedText()}`)
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 6 }) {
          Button('编辑')
            .fontSize(12)
            .height(32)
            .padding({ left: 11, right: 11 })
            .backgroundColor(AppColor.surfaceVariant)
            .fontColor(AppColor.textSecondary)
            .onClick(() => {
              this.showEditMenu = true;
            })
          Button('外观')
            .fontSize(12)
            .height(32)
            .padding({ left: 11, right: 11 })
            .backgroundColor(AppColor.surfaceVariant)
            .fontColor(AppColor.textSecondary)
            .onClick(() => {
              this.openAppearance();
            })
          Button('刷新')
            .fontSize(12)
            .height(32)
            .padding({ left: 11, right: 11 })
            .backgroundColor(AppColor.brandLight)
            .fontColor(AppColor.seed)
            .onClick(() => {
              const s = this.schedule;
              this.startImport(s !== null ? s.semesterId : '');
            })
        }
      }
      .width('100%')

      Row() {
        Text(this.semesterLabel())
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
        Text(' ▾')
          .fontSize(12)
          .fontColor(AppColor.seed)
      }
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .backgroundColor(AppColor.brandLight)
      .borderRadius(14)
      .onClick(() => {
        this.showSemesterPicker = !this.showSemesterPicker;
      })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private weekStrip() {
    Row({ space: 8 }) {
      if (this.currentTeachingWeek() > 0 && this.selectedWeek !== this.currentTeachingWeek()) {
        Text('回到本周')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
          .padding({ left: 10, right: 10, top: 7, bottom: 6 })
          .backgroundColor(AppColor.brandLight)
          .borderRadius(14)
          .onClick(() => {
            this.backToCurrentWeek();
          })
      }
      List({ scroller: this.weekScroller, space: 8 }) {
        ForEach(Array.from({ length: this.schedule !== null ? this.schedule.maxWeek : 0 }, (_: Object, i: number) => i + 1),
          (week: number) => {
            ListItem() {
              Column({ space: 1 }) {
                Text(`第${week}周`)
                  .fontSize(12)
                  .fontWeight(week === this.selectedWeek ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(week === this.selectedWeek ? Color.White : AppColor.textSecondary)
                Text(`${week}`)
                  .fontSize(9)
                  .fontColor(week === this.selectedWeek ? 'rgba(255,255,255,0.8)' : AppColor.textTertiary)
              }
              .padding({ left: 12, right: 12, top: 5, bottom: 4 })
              .backgroundColor(week === this.selectedWeek ? AppColor.seed : AppColor.card)
              .borderRadius(14)
              .onClick(() => {
                this.selectWeek(week);
              })
            }
          }, (week: number) => `${week}`)
      }
      .listDirection(Axis.Horizontal)
      .layoutWeight(1)
      .height(50)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private gridView() {
    Column({ space: 8 }) {
      // 星期表头（受“显示周六/周日”控制）
      Row() {
        Text('')
          .width(40)
        ForEach(this.visibleDays(), (day: number) => {
          Text(WEEKDAY_NAMES[day - 1])
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.textSecondary)
            .textAlign(TextAlign.Center)
            .width(this.dayColumnWidth())
        }, (day: number) => `wd-${day}`)
      }
      .width('100%')
      .height(24)

      Scroll() {
        Stack({ alignContent: Alignment.TopStart }) {
          Row() {
            // 左侧节次列
            Column() {
              ForEach(Array.from({ length: this.maxPeriod }, (_: Object, i: number) => i + 1), (p: number) => {
                Column({ space: 1 }) {
                  Text(`${p}`)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColor.textSecondary)
                  if (this.appearance.style.showPeriodTime) {
                    Text(PERIOD_START[Math.max(0, Math.min(PERIOD_START.length - 1, p - 1))])
                      .fontSize(8)
                      .fontColor(AppColor.textTertiary)
                  }
                }
                .width(40)
                .height(this.rowHeight)
                .justifyContent(FlexAlign.Center)
                .border({
                  width: { bottom: this.appearance.style.showGrid ? 0.5 : 0 },
                  color: AppColor.divider
                })
              }, (p: number) => `p${p}`)
            }
            .width(40)

            // 可见星期网格
            ForEach(this.visibleDays(), (day: number) => {
              Column() {
                ForEach(Array.from({ length: this.maxPeriod }, (_: Object, i: number) => i + 1), (p: number) => {
                  Row()
                    .width('100%')
                    .height(this.rowHeight)
                    .border({
                      width: {
                        bottom: this.appearance.style.showGrid ? 0.5 : 0,
                        left: this.appearance.style.showGrid ? 0.5 : 0
                      },
                      color: AppColor.divider
                    })
                }, (p: number) => `c${day}-${p}`)
              }
              .width(this.dayColumnWidth())
            }, (day: number) => `col-${day}`)
          }
          .width('100%')
          .height(this.maxPeriod * this.rowHeight)

          // 课程块（受配色、背景、圆角、字号、非本周设置控制）
          ForEach(this.gridEntries(), (entry: ScheduleEntry) => {
            Column({ space: 1 }) {
              if (this.isNonCurrentEntry(entry)) {
                Text('非本周')
                  .fontSize(Math.max(7, this.appearance.style.courseFontSize - 2))
                  .fontColor(this.entryColors(entry).fg)
                  .maxLines(1)
              }
              Text(entry.displayName())
                .fontSize(this.appearance.style.courseFontSize)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.entryColors(entry).fg)
                .maxLines(this.isNonCurrentEntry(entry) ? 1 : 2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .lineHeight(this.appearance.style.courseFontSize + 2)
              if ((entry.endPeriod - entry.startPeriod + 1) >= 1) {
                Text(this.cleanLoc(entry))
                  .fontSize(Math.max(7.5, this.appearance.style.courseFontSize - 1.5))
                  .fontColor(this.entryColors(entry).fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 3, right: 2, top: 3, bottom: 2 })
            .width(this.dayColumnWidth() - 3)
            .height((entry.endPeriod - entry.startPeriod + 1) * this.rowHeight - 3)
            .backgroundColor(this.entryColors(entry).bg)
            .borderRadius(this.appearance.style.cornerRadius)
            .border({
              width: { left: this.appearance.style.borderUsesCourseColor ? 2.5 : 1 },
              color: this.entryColors(entry).border
            })
            .position({
              x: 40 + this.dayOffset(entry) * this.dayColumnWidth() + 1.5,
              y: (entry.startPeriod - 1) * this.rowHeight + 1.5
            })
            .onClick(() => {
              this.sheetEntry = entry;
            })
          }, (entry: ScheduleEntry) => `${entry.sourceId}|${entry.courseName}|${entry.teacher}|${entry.location}|${entry.weekday}|${entry.startPeriod}|${entry.endPeriod}|${entry.weeksText}|${entry.weeks.join(',')}`)
        }
        .width('100%')
        .height(this.maxPeriod * this.rowHeight)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          const w = Number(newValue.width);
          if (!isNaN(w) && w > 0) {
            this.gridWidth = w;
          }
        })
      }
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      if (this.gridEntries().length === 0) {
        Text(this.appearance.style.showNonCurrent ? '本周及非本周没有课程安排' : '本周没有课程安排')
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
          .padding({ top: 2, bottom: 6 })
      }
    }
    .width('100%')
    .translate({ x: this.swipeOffsetX })
    .opacity(this.swipeOpacity)
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 22 })
        .onActionEnd((event: GestureEvent) => {
          if (event.offsetX <= -44) {
            this.swipeWeek(1);
          } else if (event.offsetX >= 44) {
            this.swipeWeek(-1);
          }
        })
    )
  }

  private sheetIsLocal(): boolean {
    const entry = this.sheetEntry;
    return entry !== null && ScheduleStore.isLocalEntry(entry);
  }

  private editSheetEntry(): void {
    const entry = this.sheetEntry;
    if (entry === null) {
      return;
    }
    this.openEditor(entry);
  }

  @Builder
  private detailSheet() {
    if (this.sheetEntry !== null) {
      Stack({ alignContent: Alignment.Bottom }) {
        // 遮罩
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.sheetEntry = null;
          })
        // 详情卡
        Column({ space: 12 }) {
          Row() {
            Column({ space: 3 }) {
              Row({ space: 8 }) {
                Text(this.sheetEntry.displayName())
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColor.text)
                if (this.sheetIsLocal()) {
                  Text('手动添加')
                    .fontSize(10)
                    .fontColor(AppColor.seed)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor(AppColor.brandLight)
                    .borderRadius(8)
                }
              }
              if (this.sheetEntry.courseCode.length > 0) {
                Text(`课序号 ${this.sheetEntry.courseCode}`)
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
                this.sheetEntry = null;
              })
          }
          .width('100%')

          Column({ space: 8 }) {
            if (this.sheetEntry.teacher.length > 0) {
              Row({ space: 8 }) {
                Text('教师').fontSize(12).fontColor(AppColor.textTertiary).width(40)
                Text(this.sheetEntry.teacher).fontSize(13).fontColor(AppColor.text)
              }
              .width('100%')
            }
            if (this.sheetEntry.location.length > 0) {
              Row({ space: 8 }) {
                Text('地点').fontSize(12).fontColor(AppColor.textTertiary).width(40)
                Text(cleanScheduleLocation(this.sheetEntry.location)).fontSize(13).fontColor(AppColor.text)
              }
              .width('100%')
            }
            Row({ space: 8 }) {
              Text('时间').fontSize(12).fontColor(AppColor.textTertiary).width(40)
              Text(this.entryTimeText(this.sheetEntry))
                .fontSize(13)
                .fontColor(AppColor.text)
            }
            .width('100%')
            if (this.sheetEntry.weeksText.length > 0) {
              Row({ space: 8 }) {
                Text('周次').fontSize(12).fontColor(AppColor.textTertiary).width(40)
                Text(this.sheetEntry.weeksText)
                  .fontSize(13)
                  .fontColor(AppColor.text)
                  .layoutWeight(1)
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(AppColor.surfaceVariant)
          .borderRadius(14)

          Row({ space: 10 }) {
            Button('编辑课程')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.seed)
              .backgroundColor(AppColor.brandLight)
              .height(42)
              .layoutWeight(1)
              .borderRadius(12)
              .onClick(() => {
                this.editSheetEntry();
              })
            Button('删除')
              .fontSize(14)
              .fontColor(AppColor.error)
              .backgroundColor('#FFEBEE')
              .height(42)
              .width(92)
              .borderRadius(12)
              .onClick(() => {
                const entry = this.sheetEntry;
                if (entry !== null) {
                  this.confirmDeleteEntry(entry);
                }
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 18, bottom: 30 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
        .margin({ left: 8, right: 8, bottom: 90 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private semesterPicker() {
    if (this.showSemesterPicker && this.semesters.length > 0) {
      Scroll() {
        Column({ space: 4 }) {
          ForEach(this.semesters, (sem: SemesterOption) => {
            Row() {
              Text(sem.label.length > 0 ? sem.label : sem.id)
                .fontSize(13)
                .fontColor(sem.id === (this.schedule !== null ? this.schedule.semesterId : '') ? AppColor.seed : AppColor.text)
                .fontWeight(sem.id === (this.schedule !== null ? this.schedule.semesterId : '') ? FontWeight.Medium : FontWeight.Regular)
                .layoutWeight(1)
              if (sem.id === (this.schedule !== null ? this.schedule.semesterId : '')) {
                Text('当前').fontSize(11).fontColor(AppColor.seed)
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .backgroundColor(sem.id === (this.schedule !== null ? this.schedule.semesterId : '') ? AppColor.brandLight : AppColor.card)
            .borderRadius(10)
            .onClick(() => {
              this.selectSemester(sem);
            })
          }, (sem: SemesterOption) => sem.id)
        }
        .width('100%')
        .padding(8)
      }
      .width('100%')
      .constraintSize({ maxHeight: 340 })
      .backgroundColor(AppColor.card)
      .borderRadius(16)
      .scrollBar(BarState.Off)
      .shadow({ radius: 18, color: 'rgba(0,30,59,0.12)', offsetY: 4 })
    }
  }

  @Builder
  private editMenuSheet() {
    if (this.showEditMenu) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0,0,0,0.32)')
          .onClick(() => {
            this.showEditMenu = false;
          })

        Column({ space: 10 }) {
          Row() {
            Text('编辑课表')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
            Blank()
            Text('关闭')
              .fontSize(14)
              .fontColor(AppColor.textSecondary)
              .onClick(() => {
                this.showEditMenu = false;
              })
          }
          .width('100%')
          .padding({ bottom: 2 })

          Row({ space: 12 }) {
            Text('＋')
              .fontSize(20)
              .fontColor(AppColor.seed)
              .width(38)
              .height(38)
              .textAlign(TextAlign.Center)
              .backgroundColor(AppColor.brandLight)
              .borderRadius(12)
            Column({ space: 2 }) {
              Text('添加课程')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
              Text('手动添加一节自己的课程')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .onClick(() => {
            this.openEditor(null);
          })

          Divider().color(AppColor.divider)

          Row({ space: 12 }) {
            Text('↺')
              .fontSize(18)
              .fontColor(AppColor.seed)
              .width(38)
              .height(38)
              .textAlign(TextAlign.Center)
              .backgroundColor(AppColor.brandLight)
              .borderRadius(12)
            Column({ space: 2 }) {
              Text('恢复教务课表')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
              Text('找回被隐藏或修改的教务课程，保留手动添加')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .onClick(() => {
            this.confirmRestoreOfficial();
          })

          Divider().color(AppColor.divider)

          Row({ space: 12 }) {
            Text('⌫')
              .fontSize(18)
              .fontColor(AppColor.error)
              .width(38)
              .height(38)
              .textAlign(TextAlign.Center)
              .backgroundColor('#FFEBEE')
              .borderRadius(12)
            Column({ space: 2 }) {
              Text('清空手动添加')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
              Text('移除所有手动添加的课程，教务课程不受影响')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .onClick(() => {
            this.confirmClearAdded();
          })
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 18, bottom: 30 })
        .backgroundColor(AppColor.card)
        .borderRadius({ topLeft: 24, topRight: 24 })
        .margin({ left: 8, right: 8, bottom: 86 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private importerWeb() {
    if (this.showImporter) {
      Web({ src: EAMS_HOME, controller: this.importerCtl })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .userAgent(DESKTOP_UA)
        .mixedMode(MixedMode.All)
        .width(1)
        .height(1)
        .opacity(0.01)
        .position({ x: 0, y: 0 })
        .onPageEnd((e) => {
          this.onImporterPageEnd(e.url);
        })
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.appearance.hasBackgroundImage()) {
        Image(this.backgroundImageSource())
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .opacity(AppTheme.isDark ? 0.28 : 0.62)
          .position({ x: 0, y: 0 })
      }

      Column() {
        if (this.schedule === null) {
          Column({ space: 14 }) {
            this.headerEmptyPlaceholder()
            if (this.importing) {
              this.loadingCard()
            } else {
              this.emptyState()
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })
        } else {
          Column({ space: 10 }) {
            this.header()
            this.semesterPicker()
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
                    const s = this.schedule;
                    this.startImport(s !== null ? s.semesterId : '');
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .backgroundColor('#FFEBEE')
              .borderRadius(12)
            }
            this.weekStrip()
            if (this.importing) {
              this.loadingCard()
            } else {
              this.gridView()
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 12 })
        }
        Blank().height(112)
      }
      .width('100%')
      .height('100%')

      this.detailSheet()
      this.editMenuSheet()
      this.importerWeb()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.isDark ? AppColor.bg : this.appearance.canvasColor())
  }

  @Builder
  private headerEmptyPlaceholder() {
    Column({ space: 2 }) {
      Text('我的课表')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Text('教务课表导入')
        .fontSize(12)
        .fontColor(AppColor.textSecondary)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ top: 4 })
  }
}