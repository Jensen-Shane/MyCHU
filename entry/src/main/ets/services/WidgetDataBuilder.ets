import { PersonalSchedule, ScheduleEntry, cleanScheduleLocation } from '../model/Schedule';
import { CalendarDateUtil } from '../model/Calendar';
import { ScheduleStore } from './ScheduleStore';

const PERIOD_START: string[] = ['08:30', '09:20', '10:25', '11:15', '14:00', '14:50', '15:55', '16:45', '19:00', '19:50', '20:40'];
const DAY_LABELS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const MAX_TODAY_CARDS: number = 3;
const MAX_WEEK_CHIPS: number = 5;

class WidgetPalette {
  bg: string;
  accent: string;

  constructor(bg: string, accent: string) {
    this.bg = bg;
    this.accent = accent;
  }
}

const PALETTE: WidgetPalette[] = [
  new WidgetPalette('#E8F0FE', '#0A5CAD'),
  new WidgetPalette('#E7F6EE', '#1E7B4D'),
  new WidgetPalette('#FFF2E0', '#B26A00'),
  new WidgetPalette('#F2E9FF', '#6B3FA0'),
  new WidgetPalette('#E5F6F9', '#0B7285'),
  new WidgetPalette('#FDECEC', '#B33A3A'),
  new WidgetPalette('#EEF2F7', '#42526E'),
  new WidgetPalette('#FFF7DC', '#8A6D00')
];

class WidgetCourse {
  start: string = '';
  period: string = '';
  name: string = '';
  place: string = '';
  bg: string = '';
  accent: string = '';
}

class TodayWidgetPayload {
  kind: string = 'today';
  state: string = 'none';
  dateLine: string = '';
  week: number = 0;
  total: number = 0;
  summary: string = '';
  emptyTitle: string = '';
  emptySub: string = '';
  courses: WidgetCourse[] = [];
}

class WeekDayPayload {
  label: string = '';
  isToday: boolean = false;
  more: number = 0;
  entries: WidgetCourse[] = [];
}

class WeekWidgetPayload {
  kind: string = 'week';
  state: string = 'none';
  week: number = 0;
  total: number = 0;
  todayIndex: number = 0;
  summary: string = '';
  emptyTitle: string = '';
  emptySub: string = '';
  days: WeekDayPayload[] = [];
}

/**
 * 桌面小组件的数据装配：读取本地课表与校历，生成卡片可用的精简 JSON。
 * FormExtensionAbility 进程与主应用隔离，调用前必须先 Prefs.init(context)。
 */
export class WidgetDataBuilder {
  private static paletteFor(name: string): WidgetPalette {
    let hash = 0;
    for (let i = 0; i < name.length; i++) {
      hash = (hash * 31 + name.charCodeAt(i)) & 0x7fffffff;
    }
    return PALETTE[hash % PALETTE.length];
  }

  private static formatPlace(entry: ScheduleEntry): string {
    const loc = cleanScheduleLocation(entry.location);
    if (loc.length > 0) {
      return `@${loc}`;
    }
    return entry.teacher.length > 0 ? entry.teacher : '';
  }

  private static toCourse(entry: ScheduleEntry): WidgetCourse {
    const c = new WidgetCourse();
    const startIdx = entry.startPeriod - 1;
    const endIdx = entry.endPeriod - 1;
    if (startIdx >= 0 && startIdx < PERIOD_START.length) {
      c.start = PERIOD_START[startIdx];
    }
    c.period = entry.startPeriod === entry.endPeriod ? `${entry.startPeriod}节` : `${entry.startPeriod}-${entry.endPeriod}节`;
    c.name = entry.displayName();
    c.place = WidgetDataBuilder.formatPlace(entry);
    const p = WidgetDataBuilder.paletteFor(c.name);
    c.bg = p.bg;
    c.accent = p.accent;
    return c;
  }

  private static resolveWeek(s: PersonalSchedule, dateKey: string): number {
    let week = ScheduleStore.getSelectedWeek();
    if (ScheduleStore.getManualWeekDay() !== dateKey) {
      const auto = ScheduleStore.currentTeachingWeekFor(s);
      if (auto > 0) {
        week = auto;
        ScheduleStore.setSelectedWeek(auto);
      }
    }
    if (week < 1 || week > s.maxWeek) {
      week = 1;
    }
    return week;
  }

  private static semesterText(s: PersonalSchedule): string {
    return s.semesterLabel.length > 0 ? s.semesterLabel : '本学期';
  }

  private static wrap(payload: Object): Record<string, string> {
    const data: Record<string, string> = {};
    data['payload'] = JSON.stringify(payload);
    return data;
  }

  static today(): Record<string, string> {
    const res = new TodayWidgetPayload();
    const now = new Date();
    const dateKey = CalendarDateUtil.todayKey(now.getTime());
    const weekday = CalendarDateUtil.weekdayOf(dateKey);
    res.dateLine = `${now.getMonth() + 1}月${now.getDate()}日 ${DAY_LABELS[weekday - 1]}`;

    const s = ScheduleStore.loadSchedule();
    if (s === null) {
      res.state = 'none';
      res.emptyTitle = '还没有课表';
      res.emptySub = '打开 MyCHU 登录并同步教务课表';
      return WidgetDataBuilder.wrap(res);
    }

    const week = WidgetDataBuilder.resolveWeek(s, dateKey);
    res.week = week;
    const list: ScheduleEntry[] = [];
    for (const e of s.entries) {
      if (e.weekday === weekday && e.isVisibleInWeek(week)) {
        list.push(e);
      }
    }
    list.sort((a: ScheduleEntry, b: ScheduleEntry) => {
      if (a.startPeriod !== b.startPeriod) {
        return a.startPeriod - b.startPeriod;
      }
      return a.endPeriod - b.endPeriod;
    });
    res.total = list.length;
    if (list.length === 0) {
      res.state = 'empty';
      res.emptyTitle = '今天没有课';
      res.emptySub = `${WidgetDataBuilder.semesterText(s)} · 第${week}周`;
      return WidgetDataBuilder.wrap(res);
    }

    res.state = 'ok';
    res.summary = list.length > MAX_TODAY_CARDS ?
      `共${list.length}节 · 另${list.length - MAX_TODAY_CARDS}节` : `共${list.length}节`;
    for (let i = 0; i < list.length && i < MAX_TODAY_CARDS; i++) {
      res.courses.push(WidgetDataBuilder.toCourse(list[i]));
    }
    return WidgetDataBuilder.wrap(res);
  }

  static weekly(): Record<string, string> {
    const res = new WeekWidgetPayload();
    const now = new Date();
    const dateKey = CalendarDateUtil.todayKey(now.getTime());
    const weekday = CalendarDateUtil.weekdayOf(dateKey);
    res.todayIndex = weekday - 1;

    const s = ScheduleStore.loadSchedule();
    if (s === null) {
      res.state = 'none';
      res.emptyTitle = '还没有课表';
      res.emptySub = '打开 MyCHU 登录并同步教务课表';
      return WidgetDataBuilder.wrap(res);
    }

    const week = WidgetDataBuilder.resolveWeek(s, dateKey);
    res.week = week;
    const buckets: ScheduleEntry[][] = [[], [], [], [], [], [], []];
    for (const e of s.entries) {
      if (e.weekday < 1 || e.weekday > 7 || !e.isVisibleInWeek(week)) {
        continue;
      }
      buckets[e.weekday - 1].push(e);
      res.total++;
    }
    for (let d = 0; d < 7; d++) {
      const sorted = buckets[d];
      sorted.sort((a: ScheduleEntry, b: ScheduleEntry) => {
        if (a.startPeriod !== b.startPeriod) {
          return a.startPeriod - b.startPeriod;
        }
        return a.endPeriod - b.endPeriod;
      });
      const day = new WeekDayPayload();
      day.label = DAY_LABELS[d];
      day.isToday = d === res.todayIndex;
      const limit = sorted.length > MAX_WEEK_CHIPS ? MAX_WEEK_CHIPS : sorted.length;
      for (let i = 0; i < limit; i++) {
        day.entries.push(WidgetDataBuilder.toCourse(sorted[i]));
      }
      day.more = sorted.length > MAX_WEEK_CHIPS ? sorted.length - MAX_WEEK_CHIPS : 0;
      res.days.push(day);
    }
    res.summary = `共${res.total}节`;
    if (res.total === 0) {
      res.state = 'empty';
      res.emptyTitle = '本周没有课';
      res.emptySub = `${WidgetDataBuilder.semesterText(s)} · 第${week}周`;
    } else {
      res.state = 'ok';
    }
    return WidgetDataBuilder.wrap(res);
  }
}