import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs } from '../common/Prefs';
import { CalendarDateUtil, CalendarWeek } from '../model/Calendar';
import { PersonalSchedule, ScheduleEntry } from '../model/Schedule';
import { CalendarStore } from './CalendarStore';
import { ScheduleStore } from './ScheduleStore';

const TAG: string = 'MyCHU';
const DOMAIN: number = 0x0000;
const KEY_SETTINGS: string = 'course_reminder_settings_v1';
const KEY_EVENT_IDS: string = 'course_calendar_event_ids_v1';
const MIN_ADVANCE: number = 5;
const MAX_ADVANCE: number = 120;
const DEFAULT_ADVANCE: number = 20;
const MAX_REMINDERS: number = 64;
const HORIZON_DAYS: number = 14;
const PERIOD_START_TIMES: string[] = ['08:30', '09:20', '10:25', '11:15', '14:00', '14:50', '15:55', '16:45', '19:00', '19:50', '20:40'];
const PERIOD_END_TIMES: string[] = ['09:15', '10:05', '11:10', '12:00', '14:45', '15:35', '16:40', '17:30', '19:45', '20:35', '21:25'];
const CALENDAR_PERMISSIONS: Permissions[] = ['ohos.permission.READ_CALENDAR', 'ohos.permission.WRITE_CALENDAR'];

export class CourseReminderSettings {
  enabled: boolean = true;
  advance: number = DEFAULT_ADVANCE;

  toJson(): Record<string, Object> {
    const obj: Record<string, Object> = {};
    obj['enabled'] = this.enabled;
    obj['advance'] = this.advance;
    return obj;
  }

  static fromJson(raw: Record<string, Object>): CourseReminderSettings {
    const s = new CourseReminderSettings();
    s.enabled = raw['enabled'] !== false;
    let advance = DEFAULT_ADVANCE;
    const adv = raw['advance'];
    if (typeof adv === 'number') {
      advance = Math.floor(adv as number);
    } else if (typeof adv === 'string') {
      const parsed = parseInt(adv as string, 10);
      if (!isNaN(parsed)) {
        advance = parsed;
      }
    }
    s.advance = Math.max(MIN_ADVANCE, Math.min(MAX_ADVANCE, advance));
    return s;
  }
}

export class ReminderRefreshResult {
  ok: boolean = false;
  count: number = 0;
  reason: string = '';
  message: string = '';

  constructor(ok: boolean = false, count: number = 0, reason: string = '', message: string = '') {
    this.ok = ok;
    this.count = count;
    this.reason = reason;
    this.message = message;
  }
}

class UpcomingCourse {
  key: string = '';
  triggerMs: number = 0;
  startMs: number = 0;
  endMs: number = 0;
  title: string = '';
  description: string = '';
  location: string = '';
}

/**
 * 课前提醒：鸿蒙手机端第三方应用的代理提醒（ReminderAgent）受系统管控，自用调试签名无法直接发布；
 * 因此按官方建议改用 Calendar Kit，把未来 14 天的课程作为系统日程写入默认日历，
 * 并通过日程的 reminderTime 让系统日历在课前提醒。应用每次打开/修改课表后会自动重排。
 */
export class CourseReminderService {
  private static pending: Promise<ReminderRefreshResult> | null = null;
  private static appContext: common.UIAbilityContext | null = null;

  static setContext(context: common.UIAbilityContext): void {
    CourseReminderService.appContext = context;
  }

  static loadSettings(): CourseReminderSettings {
    const raw = Prefs.getString(KEY_SETTINGS, '');
    if (raw.length > 0) {
      try {
        const obj = JSON.parse(raw) as Record<string, Object>;
        return CourseReminderSettings.fromJson(obj);
      } catch (e) {
        // ignore
      }
    }
    return new CourseReminderSettings();
  }

  static saveSettings(settings: CourseReminderSettings): void {
    settings.advance = Math.max(MIN_ADVANCE, Math.min(MAX_ADVANCE, Math.floor(settings.advance)));
    Prefs.putString(KEY_SETTINGS, JSON.stringify(settings.toJson()));
    const rev = AppStorage.get<number>('courseReminderRevision');
    AppStorage.setOrCreate('courseReminderRevision', (rev ?? 0) + 1);
  }

  static hasCalendarPermission(): boolean {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId = info.appInfo.accessTokenId;
      const atManager = abilityAccessCtrl.createAtManager();
      for (const permission of CALENDAR_PERMISSIONS) {
        if (atManager.checkAccessTokenSync(tokenId, permission) !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
          return false;
        }
      }
      return true;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'course reminder check calendar permission failed: %{public}s', `${e}`);
      return false;
    }
  }

  static async requestCalendarPermission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      await atManager.requestPermissionsFromUser(context, CALENDAR_PERMISSIONS);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'course reminder request calendar permission failed: %{public}s', `${e}`);
    }
    return CourseReminderService.hasCalendarPermission();
  }

  private static loadTrackedIds(): number[] {
    const raw = Prefs.getString(KEY_EVENT_IDS, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed = JSON.parse(raw) as number[];
      if (Array.isArray(parsed)) {
        const out: number[] = [];
        for (const item of parsed) {
          if (typeof item === 'number' && item > 0) {
            out.push(item);
          }
        }
        return out;
      }
    } catch (e) {
      // ignore
    }
    return [];
  }

  private static saveTrackedIds(ids: number[]): void {
    Prefs.putString(KEY_EVENT_IDS, JSON.stringify(ids));
  }

  private static async deleteTrackedEvents(calendar: calendarManager.Calendar): Promise<void> {
    const ids = CourseReminderService.loadTrackedIds();
    for (const id of ids) {
      try {
        await calendar.deleteEvent(id);
      } catch (e) {
        // 用户可能已在系统日历中手动删除该日程，忽略即可。
      }
    }
    CourseReminderService.saveTrackedIds([]);
  }

  /** 取消全部课程提醒日程（退出登录时调用）。 */
  static async clearAll(): Promise<void> {
    const context = CourseReminderService.appContext;
    if (context === null) {
      CourseReminderService.saveTrackedIds([]);
      return;
    }
    if (!CourseReminderService.hasCalendarPermission()) {
      CourseReminderService.saveTrackedIds([]);
      return;
    }
    try {
      const manager = calendarManager.getCalendarManager(context);
      const calendar = await manager.getCalendar();
      await CourseReminderService.deleteTrackedEvents(calendar);
    } catch (e) {
      hilog.info(DOMAIN, TAG, 'course reminder clear all: %{public}s', `${e}`);
    }
  }

  static hasCalendarFor(schedule: PersonalSchedule): boolean {
    const calendar = CalendarStore.loadCurrent();
    if (calendar === null) {
      return false;
    }
    const term = calendar.term.label();
    return CalendarDateUtil.termLabelsMatch(term, schedule.semesterLabel);
  }

  static refresh(context?: common.UIAbilityContext, requestPermission: boolean = false): Promise<ReminderRefreshResult> {
    if (context !== undefined) {
      CourseReminderService.appContext = context;
    }
    if (CourseReminderService.pending !== null) {
      return CourseReminderService.pending;
    }
    const task = CourseReminderService.doRefresh(requestPermission);
    CourseReminderService.pending = task;
    task.then(() => {
      if (CourseReminderService.pending === task) {
        CourseReminderService.pending = null;
      }
    }).catch(() => {
      if (CourseReminderService.pending === task) {
        CourseReminderService.pending = null;
      }
    });
    return task;
  }

  private static async doRefresh(requestPermission: boolean = false): Promise<ReminderRefreshResult> {
    const settings = CourseReminderService.loadSettings();
    if (!settings.enabled) {
      await CourseReminderService.clearCalendarEvents();
      return new ReminderRefreshResult(true, 0, 'disabled', '课前提醒已关闭');
    }
    if (Prefs.getString('account_uid', '').length === 0) {
      await CourseReminderService.clearCalendarEvents();
      return new ReminderRefreshResult(false, 0, 'not-logged-in', '登录后可开启课前提醒');
    }
    const schedule = ScheduleStore.loadSchedule();
    if (schedule === null) {
      await CourseReminderService.clearCalendarEvents();
      return new ReminderRefreshResult(false, 0, 'no-schedule', '请先导入教务课表');
    }
    let granted = CourseReminderService.hasCalendarPermission();
    if (!granted && requestPermission && CourseReminderService.appContext !== null) {
      granted = await CourseReminderService.requestCalendarPermission(CourseReminderService.appContext);
    }
    if (!granted) {
      return new ReminderRefreshResult(false, 0, 'no-calendar-permission', '尚未授权日历权限，授权后写入系统日历');
    }
    if (!CourseReminderService.hasCalendarFor(schedule)) {
      await CourseReminderService.clearCalendarEvents();
      return new ReminderRefreshResult(false, 0, 'no-calendar', '尚未校准教学周，请先打开一次校历');
    }
    const context = CourseReminderService.appContext;
    if (context === null) {
      return new ReminderRefreshResult(false, 0, 'error', '应用尚未就绪，请稍后重试');
    }
    const schoolCalendar = CalendarStore.loadCurrent();
    if (schoolCalendar === null) {
      await CourseReminderService.clearCalendarEvents();
      return new ReminderRefreshResult(false, 0, 'no-calendar', '尚未校准教学周，请先打开一次校历');
    }
    const nowMs = Date.now();
    const todayKey = CalendarDateUtil.todayKey(nowMs);
    const horizonKey = CalendarDateUtil.addDays(todayKey, HORIZON_DAYS);
    const horizonMs = nowMs + HORIZON_DAYS * 24 * 3600 * 1000;
    const events: UpcomingCourse[] = [];
    const seen: string[] = [];
    const weeks: CalendarWeek[] = schoolCalendar.weeks;
    for (const week of weeks) {
      if (week.endDate < todayKey || week.startDate > horizonKey) {
        continue;
      }
      for (const entry of schedule.entries) {
        if (!entry.isVisibleInWeek(week.week)) {
          continue;
        }
        if (entry.weekday < 1 || entry.weekday > 7) {
          continue;
        }
        const startWeekday = CalendarDateUtil.weekdayOf(week.startDate);
        const offset = (entry.weekday - startWeekday + 7) % 7;
        const dateKey = CalendarDateUtil.addDays(week.startDate, offset);
        if (dateKey < todayKey || dateKey > horizonKey) {
          continue;
        }
        const startIndex = Math.max(0, Math.min(PERIOD_START_TIMES.length - 1, entry.startPeriod - 1));
        const endIndex = Math.max(startIndex, Math.min(PERIOD_END_TIMES.length - 1, entry.endPeriod - 1));
        const startParts = PERIOD_START_TIMES[startIndex].split(':');
        const endParts = PERIOD_END_TIMES[endIndex].split(':');
        if (startParts.length !== 2 || endParts.length !== 2) {
          continue;
        }
        const dateParts = dateKey.split('-');
        if (dateParts.length !== 3) {
          continue;
        }
        const y = parseInt(dateParts[0], 10);
        const m = parseInt(dateParts[1], 10);
        const d = parseInt(dateParts[2], 10);
        const startHour = parseInt(startParts[0], 10);
        const startMinute = parseInt(startParts[1], 10);
        const endHour = parseInt(endParts[0], 10);
        const endMinute = parseInt(endParts[1], 10);
        const classStartMs = Date.UTC(y, m - 1, d, startHour - 8, startMinute);
        const classEndMs = Date.UTC(y, m - 1, d, endHour - 8, endMinute);
        const triggerMs = classStartMs - settings.advance * 60 * 1000;
        if (triggerMs <= nowMs + 1000 || triggerMs > horizonMs) {
          continue;
        }
        const eventKey = `${ScheduleStore.entryKey(entry)}|${dateKey}|${entry.startPeriod}`;
        if (seen.indexOf(eventKey) >= 0) {
          continue;
        }
        seen.push(eventKey);
        const upcoming = new UpcomingCourse();
        upcoming.key = eventKey;
        upcoming.triggerMs = triggerMs;
        upcoming.startMs = classStartMs;
        upcoming.endMs = classEndMs;
        upcoming.title = `即将上课：${entry.displayName()}`;
        const location = entry.location.trim();
        upcoming.location = location;
        upcoming.description = `${PERIOD_START_TIMES[startIndex]}-${PERIOD_END_TIMES[endIndex]}${location.length > 0 ? ' · ' + location : ''}（MyCHU 课前提醒）`;
        events.push(upcoming);
      }
    }
    events.sort((a: UpcomingCourse, b: UpcomingCourse) => a.startMs - b.startMs);
    const count = Math.min(MAX_REMINDERS, events.length);
    try {
      const manager = calendarManager.getCalendarManager(context);
      const calendar = await manager.getCalendar();
      await CourseReminderService.deleteTrackedEvents(calendar);
      const added: number[] = [];
      for (let i = 0; i < count; i++) {
        const upcoming = events[i];
        const event: calendarManager.Event = {
          type: calendarManager.EventType.NORMAL,
          title: upcoming.title,
          location: { location: upcoming.location },
          startTime: upcoming.startMs,
          endTime: upcoming.endMs,
          reminderTime: [settings.advance],
          description: upcoming.description
        };
        try {
          const id = await calendar.addEvent(event);
          added.push(id);
        } catch (e) {
          hilog.warn(DOMAIN, TAG, 'course reminder add calendar event failed: %{public}s', `${e}`);
          CourseReminderService.saveTrackedIds(added);
          if (added.length === 0) {
            return new ReminderRefreshResult(false, 0, 'error', '写入系统日历失败，请稍后重试');
          }
          break;
        }
      }
      CourseReminderService.saveTrackedIds(added);
      if (added.length > 0) {
        hilog.info(DOMAIN, TAG, 'course reminders synced to calendar: %{public}d', added.length);
      }
      return new ReminderRefreshResult(true, added.length, 'ok',
        added.length > 0 ? `已同步 ${added.length} 个课前提醒到系统日历` : '未来两周没有待提醒的课程');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'course reminder calendar error: %{public}s', `${e}`);
      return new ReminderRefreshResult(false, 0, 'error', '系统日历暂不可用，请稍后重试');
    }
  }

  private static async clearCalendarEvents(): Promise<void> {
    await CourseReminderService.clearAll();
  }
}