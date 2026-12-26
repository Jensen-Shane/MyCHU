import { Prefs } from '../common/Prefs';
import { PersonalSchedule, ScheduleEntry, SemesterOption } from '../model/Schedule';
import { ScheduleUserLayer } from '../model/ScheduleUserLayer';
import { CalendarDataUtil, CalendarDateUtil } from '../model/Calendar';
import { CalendarStore } from './CalendarStore';

const KEY_SCHEDULE: string = 'schedule_current_v1';
const KEY_SEMESTERS: string = 'schedule_semesters_v1';
const KEY_SELECTED_WEEK: string = 'schedule_selected_week_v1';
const KEY_SEMESTER_ID: string = 'schedule_selected_semester_v1';
const KEY_WEEK_MANUAL_DAY: string = 'schedule_week_manual_day_v1';
const KEY_USER_LAYER: string = 'schedule_user_layer_v1';

/** 课表本地存储（单账号，最新导入的一份保存在本机，并叠加用户编辑层）。 */
export class ScheduleStore {
  /** 课表数据或当前查看周次变化时的回调（由应用进程注册，用于刷新桌面小组件）。 */
  static onChanged: (() => void) | null = null;

  static notifyChanged(): void {
    const callback = ScheduleStore.onChanged;
    if (callback !== null) {
      try {
        callback();
      } catch (e) {
        // 刷新桌面卡片失败不应影响课表本身的保存与展示
      }
    }
  }

  private static readRawSchedule(): PersonalSchedule | null {
    const raw = Prefs.getString(KEY_SCHEDULE, '');
    if (raw.length === 0) {
      return null;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, Object>;
      const s = PersonalSchedule.fromJson(obj);
      if (s.entries.length === 0 && s.semesterId.length === 0) {
        return null;
      }
      return s;
    } catch (e) {
      return null;
    }
  }

  private static loadLayers(): Record<string, ScheduleUserLayer> {
    const out: Record<string, ScheduleUserLayer> = {};
    const raw = Prefs.getString(KEY_USER_LAYER, '');
    if (raw.length === 0) {
      return out;
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      for (const key of Object.keys(parsed)) {
        const value = parsed[key];
        if (value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value)) {
          out[key] = ScheduleUserLayer.fromJson(value as Record<string, Object>);
        }
      }
    } catch (e) {
      // ignore
    }
    return out;
  }

  private static saveLayers(layers: Record<string, ScheduleUserLayer>): void {
    const out: Record<string, Object> = {};
    for (const key of Object.keys(layers)) {
      out[key] = layers[key].toJson();
    }
    Prefs.putString(KEY_USER_LAYER, JSON.stringify(out));
  }

  private static layerScope(schedule: PersonalSchedule): string {
    return schedule.semesterId.length > 0 ? schedule.semesterId : '__default__';
  }

  private static layerFor(layers: Record<string, ScheduleUserLayer>, schedule: PersonalSchedule): ScheduleUserLayer {
    const scope = ScheduleStore.layerScope(schedule);
    const existing = layers[scope];
    if (existing !== undefined) {
      return existing;
    }
    const created = new ScheduleUserLayer();
    layers[scope] = created;
    return created;
  }

  /** 课程稳定标识：远程课程用 sourceId，手动添加课程同样使用 local-* 作为 sourceId。 */
  static entryKey(entry: ScheduleEntry): string {
    if (entry.sourceId.length > 0) {
      return `sid:${entry.sourceId}`;
    }
    return `fb:${entry.courseName}|${entry.weekday}|${entry.startPeriod}|${entry.endPeriod}|${entry.weeksText}`;
  }

  static isLocalEntry(entry: ScheduleEntry): boolean {
    return entry.sourceId.startsWith('local-') || entry.courseSequence.startsWith('local-');
  }

  static cloneEntry(entry: ScheduleEntry): ScheduleEntry {
    return ScheduleEntry.fromJson(entry.toJson());
  }

  /** 原始教务课表（不含用户编辑图层）。 */
  static loadRawSchedule(): PersonalSchedule | null {
    return ScheduleStore.readRawSchedule();
  }

  /** 页面使用的课表：原始教务课表 + 用户编辑图层。 */
  static loadSchedule(): PersonalSchedule | null {
    const raw = ScheduleStore.readRawSchedule();
    if (raw === null) {
      return null;
    }
    return ScheduleStore.applyLayer(raw);
  }

  private static applyLayer(raw: PersonalSchedule): PersonalSchedule {
    const layers = ScheduleStore.loadLayers();
    const scope = ScheduleStore.layerScope(raw);
    const layer = layers[scope];
    if (layer === undefined || !layer.hasChanges()) {
      return raw;
    }
    const materialized = new PersonalSchedule();
    materialized.semesterId = raw.semesterId;
    materialized.semesterLabel = raw.semesterLabel;
    materialized.maxWeek = raw.maxWeek;
    materialized.fetchedAt = raw.fetchedAt;
    for (const entry of raw.entries) {
      const key = ScheduleStore.entryKey(entry);
      if (layer.isDeleted(key)) {
        continue;
      }
      const override = layer.overrides[key];
      if (override !== undefined) {
        materialized.entries.push(ScheduleStore.cloneEntry(override));
      } else {
        materialized.entries.push(ScheduleStore.cloneEntry(entry));
      }
    }
    for (const local of layer.added) {
      materialized.entries.push(ScheduleStore.cloneEntry(local));
    }
    return materialized;
  }

  /** 保存从教务导入的原始课表；用户编辑图层不动，加载时会自动叠加。 */
  static saveSchedule(schedule: PersonalSchedule): void {
    Prefs.putString(KEY_SCHEDULE, JSON.stringify(schedule.toJson()));
    ScheduleStore.bump();
  }

  static hasManualChanges(schedule: PersonalSchedule | null): boolean {
    if (schedule === null) {
      return false;
    }
    const layers = ScheduleStore.loadLayers();
    const layer = layers[ScheduleStore.layerScope(schedule)];
    return layer !== undefined && layer.hasChanges();
  }

  static hasAddedCourses(schedule: PersonalSchedule | null): boolean {
    if (schedule === null) {
      return false;
    }
    const layers = ScheduleStore.loadLayers();
    const layer = layers[ScheduleStore.layerScope(schedule)];
    return layer !== undefined && layer.added.length > 0;
  }

  /**
   * 保存用户编辑：
   * - original 为 null 表示新增手动课程（edited.sourceId 必须是 local-*）；
   * - original 为手动课程表示修改该手动课程；
   * - original 为远程课程表示保存覆盖副本（key 取原始 sourceId，刷新教务后仍生效）。
   */
  static saveUserEntry(original: ScheduleEntry | null, edited: ScheduleEntry): boolean {
    const raw = ScheduleStore.readRawSchedule();
    if (raw === null) {
      return false;
    }
    const layers = ScheduleStore.loadLayers();
    const layer = ScheduleStore.layerFor(layers, raw);
    const editedCopy = ScheduleStore.cloneEntry(edited);
    if (original === null) {
      layer.added.push(editedCopy);
    } else if (ScheduleStore.isLocalEntry(original)) {
      const key = ScheduleStore.entryKey(original);
      let replaced = false;
      for (let i = 0; i < layer.added.length; i++) {
        if (ScheduleStore.entryKey(layer.added[i]) === key) {
          layer.added[i] = editedCopy;
          replaced = true;
          break;
        }
      }
      if (!replaced) {
        layer.added.push(editedCopy);
      }
    } else {
      const key = ScheduleStore.entryKey(original);
      editedCopy.sourceId = original.sourceId;
      if (editedCopy.courseSequence.length === 0) {
        editedCopy.courseSequence = original.courseSequence;
      }
      layer.overrides[key] = editedCopy;
    }
    ScheduleStore.saveLayers(layers);
    ScheduleStore.bump();
    return true;
  }

  /** 删除课程：远程课程记入删除集，可随时“恢复教务课表”找回；手动课程直接移出。 */
  static deleteUserEntry(original: ScheduleEntry): boolean {
    const raw = ScheduleStore.readRawSchedule();
    if (raw === null) {
      return false;
    }
    const layers = ScheduleStore.loadLayers();
    const layer = ScheduleStore.layerFor(layers, raw);
    const key = ScheduleStore.entryKey(original);
    if (ScheduleStore.isLocalEntry(original)) {
      const kept: ScheduleEntry[] = [];
      for (const entry of layer.added) {
        if (ScheduleStore.entryKey(entry) !== key) {
          kept.push(entry);
        }
      }
      layer.added = kept;
    } else {
      if (layer.deletedKeys.indexOf(key) < 0) {
        layer.deletedKeys.push(key);
      }
      const keptOverrides: Record<string, ScheduleEntry> = {};
      for (const overrideKey of Object.keys(layer.overrides)) {
        if (overrideKey !== key) {
          keptOverrides[overrideKey] = layer.overrides[overrideKey];
        }
      }
      layer.overrides = keptOverrides;
    }
    ScheduleStore.saveLayers(layers);
    ScheduleStore.bump();
    return true;
  }

  /** 恢复教务课表：清空对远程课程的修改与删除，保留手动添加的课程。 */
  static restoreOfficial(schedule: PersonalSchedule): void {
    const layers = ScheduleStore.loadLayers();
    const layer = ScheduleStore.layerFor(layers, schedule);
    layer.overrides = {};
    layer.deletedKeys = [];
    ScheduleStore.saveLayers(layers);
    ScheduleStore.bump();
  }

  /** 清空手动添加的课程；远程课程的编辑与删除保持不变。 */
  static clearAddedCourses(schedule: PersonalSchedule): void {
    const layers = ScheduleStore.loadLayers();
    const layer = ScheduleStore.layerFor(layers, schedule);
    layer.added = [];
    ScheduleStore.saveLayers(layers);
    ScheduleStore.bump();
  }

  /** 判断候选课程是否与当前课表（排除 original 自身）在时间与周次上冲突。 */
  static findConflicts(schedule: PersonalSchedule, candidate: ScheduleEntry, original: ScheduleEntry | null): ScheduleEntry[] {
    const out: ScheduleEntry[] = [];
    const originalKey = original !== null ? ScheduleStore.entryKey(original) : '';
    for (const entry of schedule.entries) {
      if (originalKey.length > 0 && ScheduleStore.entryKey(entry) === originalKey) {
        continue;
      }
      if (entry.weekday !== candidate.weekday) {
        continue;
      }
      if (candidate.startPeriod > entry.endPeriod || entry.startPeriod > candidate.endPeriod) {
        continue;
      }
      if (ScheduleStore.weeksOverlap(candidate, entry, schedule.maxWeek)) {
        out.push(entry);
      }
    }
    return out;
  }

  private static weeksOverlap(a: ScheduleEntry, b: ScheduleEntry, maxWeek: number): boolean {
    const aWeeks = a.isVisibleInWeek(1) && a.weeks.length === 0 && a.practiceWeeks.length === 0 ?
      ScheduleStore.allWeeks(maxWeek) : ScheduleStore.effectiveWeeks(a);
    const bWeeks = b.isVisibleInWeek(1) && b.weeks.length === 0 && b.practiceWeeks.length === 0 ?
      ScheduleStore.allWeeks(maxWeek) : ScheduleStore.effectiveWeeks(b);
    for (const week of aWeeks) {
      if (bWeeks.indexOf(week) >= 0) {
        return true;
      }
    }
    return false;
  }

  private static allWeeks(maxWeek: number): number[] {
    const out: number[] = [];
    const limit = maxWeek > 0 ? maxWeek : 26;
    for (let i = 1; i <= limit; i++) {
      out.push(i);
    }
    return out;
  }

  private static effectiveWeeks(entry: ScheduleEntry): number[] {
    const out: number[] = [];
    for (const w of entry.weeks) {
      if (out.indexOf(w) < 0) {
        out.push(w);
      }
    }
    for (const w of entry.practiceWeeks) {
      if (out.indexOf(w) < 0) {
        out.push(w);
      }
    }
    return out;
  }

  static loadSemesters(): SemesterOption[] {
    const out: SemesterOption[] = [];
    const raw = Prefs.getString(KEY_SEMESTERS, '');
    if (raw.length === 0) {
      return out;
    }
    try {
      const list = JSON.parse(raw) as Object[];
      for (const item of list) {
        out.push(SemesterOption.fromJson(item as Record<string, Object>));
      }
    } catch (e) {
      // ignore
    }
    return out;
  }

  static saveSemesters(semesters: SemesterOption[]): void {
    const list: Record<string, Object>[] = [];
    for (const s of semesters) {
      list.push(s.toJson());
    }
    Prefs.putString(KEY_SEMESTERS, JSON.stringify(list));
  }

  static getSelectedWeek(): number {
    const v = Prefs.getString(KEY_SELECTED_WEEK, '1');
    const n = parseInt(v, 10);
    return isNaN(n) || n < 1 ? 1 : n;
  }

  static setSelectedWeek(week: number): void {
    Prefs.putString(KEY_SELECTED_WEEK, `${week}`);
  }

  static getSelectedSemesterId(): string {
    return Prefs.getString(KEY_SEMESTER_ID, '');
  }

  static setSelectedSemesterId(id: string): void {
    Prefs.putString(KEY_SEMESTER_ID, id);
  }

  /** 记录用户当天手动切换过周次；当天内不再自动跳回当前教学周。 */
  static getManualWeekDay(): string {
    return Prefs.getString(KEY_WEEK_MANUAL_DAY, '');
  }

  static setManualWeekDay(day: string): void {
    if (day.length === 0) {
      Prefs.remove(KEY_WEEK_MANUAL_DAY);
    } else {
      Prefs.putString(KEY_WEEK_MANUAL_DAY, day);
    }
  }

  /**
   * 根据已缓存的校历计算当前教学周（原版 scheduleWeekForTeachingWeek 的简化）：
   * 仅当今天处于该学期的非假期教学周、学期标签与课表一致且周次在课表范围内时返回周次，否则返回 0。
   */
  static currentTeachingWeekFor(schedule: PersonalSchedule): number {
    const today = CalendarDateUtil.todayKey();
    const manualDay = ScheduleStore.getManualWeekDay();
    if (manualDay.length > 0 && manualDay !== today) {
      Prefs.remove(KEY_WEEK_MANUAL_DAY);
    }
    const calendar = CalendarStore.loadCurrent();
    if (calendar === null) {
      return 0;
    }
    const info = CalendarDataUtil.currentTeachingWeek(calendar, today);
    if (info === null) {
      return 0;
    }
    if (!CalendarDateUtil.termLabelsMatch(info.term, schedule.semesterLabel)) {
      return 0;
    }
    if (info.week < 1 || info.week > schedule.maxWeek) {
      return 0;
    }
    return info.week;
  }

  static bump(): void {
    const rev = AppStorage.get<number>('scheduleRevision');
    AppStorage.setOrCreate('scheduleRevision', (rev ?? 0) + 1);
    ScheduleStore.notifyChanged();
  }
}