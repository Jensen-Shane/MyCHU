/**
 * 校历数据模型（对齐原项目 lib/apps/academic_calendar/academic_calendar_models.dart）。
 * 日期统一用东八区自然日字符串 YYYY-MM-DD 存储，避免时区偏移问题。
 */

export class CalendarTerm {
  academicYear: string = '';
  semester: number = 0;
  description: string = '';
  startDate: string = '';
  color: string = '';

  constructor(academicYear: string = '', semester: number = 0) {
    this.academicYear = academicYear;
    this.semester = semester;
  }

  id(): string {
    return `${this.academicYear}.${this.semester}`;
  }

  label(): string {
    return `${CalendarDateUtil.displayAcademicYear(this.academicYear)}学年第${this.semester}学期`;
  }
}

export class CalendarWeek {
  week: number = 0;
  startDate: string = '';
  endDate: string = '';
  isHoliday: boolean = false;
  event: string = '';
  eventColor: string = '';

  contains(dateKey: string): boolean {
    return dateKey >= this.startDate && dateKey <= this.endDate;
  }
}

export class CalendarEvent {
  date: string = '';
  title: string = '';
  color: string = '';
  /** true = 节假日（schoolTimeListCommon），false = 特殊事件（schoolTimeListSpe） */
  isCommonHoliday: boolean = false;
  sourceType: number = 1;
}

export class CalendarData {
  term: CalendarTerm = new CalendarTerm();
  weeks: CalendarWeek[] = [];
  events: CalendarEvent[] = [];

  weekFor(dateKey: string): CalendarWeek | null {
    for (const week of this.weeks) {
      if (week.contains(dateKey)) {
        return week;
      }
    }
    return null;
  }
}

export class CalendarTermJson {
  academicYear: string = '';
  semester: number = 0;
  description: string = '';
  startDate: string = '';
  color: string = '';
}

export class CalendarWeekJson {
  week: number = 0;
  startDate: string = '';
  endDate: string = '';
  isHoliday: boolean = false;
  event: string = '';
  eventColor: string = '';
}

export class CalendarEventJson {
  date: string = '';
  title: string = '';
  color: string = '';
  isCommonHoliday: boolean = false;
  sourceType: number = 1;
}

export class CalendarDataJson {
  term: CalendarTermJson = new CalendarTermJson();
  weeks: CalendarWeekJson[] = [];
  events: CalendarEventJson[] = [];
}

export class TeachingWeekInfo {
  week: number = 0;
  term: string = '';
  termStartDate: string = '';
}

export class CalendarDateUtil {
  static pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  /** 东八区今天，YYYY-MM-DD。 */
  static todayKey(nowMs: number = Date.now()): string {
    const d = new Date(nowMs + 8 * 3600 * 1000);
    return `${d.getUTCFullYear()}-${CalendarDateUtil.pad2(d.getUTCMonth() + 1)}-${CalendarDateUtil.pad2(d.getUTCDate())}`;
  }

  /** 东八区当前毫秒时间对应的 ISO 星期（1=周一 … 7=周日）。 */
  static weekdayOf(dateKey: string): number {
    const parts = dateKey.split('-');
    if (parts.length !== 3) {
      return 1;
    }
    const y = parseInt(parts[0], 10);
    const m = parseInt(parts[1], 10);
    const d = parseInt(parts[2], 10);
    const utc = Date.UTC(y, m - 1, d);
    const day = new Date(utc).getUTCDay();
    return day === 0 ? 7 : day;
  }

  /** 给 YYYY-MM-DD 加天数，返回 YYYY-MM-DD。 */
  static addDays(dateKey: string, offset: number): string {
    const parts = dateKey.split('-');
    if (parts.length !== 3) {
      return dateKey;
    }
    const y = parseInt(parts[0], 10);
    const m = parseInt(parts[1], 10);
    const d = parseInt(parts[2], 10);
    const dt = new Date(Date.UTC(y, m - 1, d + offset));
    return `${dt.getUTCFullYear()}-${CalendarDateUtil.pad2(dt.getUTCMonth() + 1)}-${CalendarDateUtil.pad2(dt.getUTCDate())}`;
  }

  static sameDate(a: string, b: string): boolean {
    return a === b;
  }

  static monthDay(dateKey: string): string {
    const parts = dateKey.split('-');
    if (parts.length !== 3) {
      return dateKey;
    }
    return `${parseInt(parts[1], 10)}月${parseInt(parts[2], 10)}日`;
  }

  static dayOfMonth(dateKey: string): number {
    const parts = dateKey.split('-');
    return parts.length === 3 ? parseInt(parts[2], 10) : 1;
  }

  static monthOf(dateKey: string): number {
    const parts = dateKey.split('-');
    return parts.length === 3 ? parseInt(parts[1], 10) : 1;
  }

  static displayAcademicYear(value: string): string {
    const trimmed = value.trim();
    if (/^\d{4}$/.test(trimmed)) {
      const year = parseInt(trimmed, 10);
      return `${year - 1}-${year}`;
    }
    return trimmed;
  }

  /** 归一化学期标签，用于把校历学期与教务课表学期对齐（同原版 normalizeAcademicCalendarTermLabel）。 */
  static normalizeTermLabel(value: string): string {
    let s = value.trim().replace(/\s+/g, '');
    s = s.replace(/－/g, '-').replace(/—/g, '-').replace(/–/g, '-');
    s = s.replace(/秋季学期/g, '1').replace(/秋学期/g, '1').replace(/春季学期/g, '2').replace(/春学期/g, '2');
    s = s.replace(/第一/g, '1').replace(/第二/g, '2').replace(/第三/g, '3').replace(/第四/g, '4')
      .replace(/第五/g, '5').replace(/第六/g, '6').replace(/第七/g, '7').replace(/第八/g, '8')
      .replace(/第九/g, '9').replace(/第十/g, '10');
    s = s.replace(/一/g, '1').replace(/二/g, '2').replace(/三/g, '3').replace(/四/g, '4')
      .replace(/五/g, '5').replace(/六/g, '6').replace(/七/g, '7').replace(/八/g, '8')
      .replace(/九/g, '9').replace(/十/g, '10');
    s = s.replace(/学年/g, '').replace(/学期/g, '').replace(/第/g, '');
    s = s.replace(/[^0-9a-zA-Z\u4e00-\u9fff]/g, '');
    return s.toLowerCase();
  }

  static termLabelsMatch(left: string, right: string): boolean {
    const a = CalendarDateUtil.normalizeTermLabel(left);
    const b = CalendarDateUtil.normalizeTermLabel(right);
    return a.length > 0 && a === b;
  }
}

export class CalendarDataUtil {
  static toJson(data: CalendarData): CalendarDataJson {
    const out = new CalendarDataJson();
    out.term.academicYear = data.term.academicYear;
    out.term.semester = data.term.semester;
    out.term.description = data.term.description;
    out.term.startDate = data.term.startDate;
    out.term.color = data.term.color;
    for (const w of data.weeks) {
      const jw = new CalendarWeekJson();
      jw.week = w.week;
      jw.startDate = w.startDate;
      jw.endDate = w.endDate;
      jw.isHoliday = w.isHoliday;
      jw.event = w.event;
      jw.eventColor = w.eventColor;
      out.weeks.push(jw);
    }
    for (const e of data.events) {
      const je = new CalendarEventJson();
      je.date = e.date;
      je.title = e.title;
      je.color = e.color;
      je.isCommonHoliday = e.isCommonHoliday;
      je.sourceType = e.sourceType;
      out.events.push(je);
    }
    return out;
  }

  static fromJson(json: CalendarDataJson): CalendarData | null {
    if (json === null || json === undefined || json.term === undefined || json.term === null) {
      return null;
    }
    const data = new CalendarData();
    data.term.academicYear = json.term.academicYear;
    data.term.semester = json.term.semester;
    data.term.description = json.term.description;
    data.term.startDate = json.term.startDate;
    data.term.color = json.term.color;
    if (Array.isArray(json.weeks)) {
      for (const jw of json.weeks) {
        const w = new CalendarWeek();
        w.week = jw.week;
        w.startDate = jw.startDate;
        w.endDate = jw.endDate;
        w.isHoliday = jw.isHoliday;
        w.event = jw.event;
        w.eventColor = jw.eventColor;
        data.weeks.push(w);
      }
    }
    if (Array.isArray(json.events)) {
      for (const je of json.events) {
        const e = new CalendarEvent();
        e.date = je.date;
        e.title = je.title;
        e.color = je.color;
        e.isCommonHoliday = je.isCommonHoliday;
        e.sourceType = je.sourceType;
        data.events.push(e);
      }
    }
    return data;
  }

  /** 今日所在教学周（仅当今天处于非假期的教学周时返回，否则 null）。 */
  static currentTeachingWeek(data: CalendarData, todayKey: string): TeachingWeekInfo | null {
    const w = data.weekFor(todayKey);
    if (w === null || w.isHoliday) {
      return null;
    }
    const info = new TeachingWeekInfo();
    info.week = w.week;
    info.term = data.term.label();
    info.termStartDate = data.term.startDate;
    return info;
  }
}