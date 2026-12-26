import {
  CalendarData,
  CalendarDateUtil,
  CalendarEvent,
  CalendarTerm,
  CalendarWeek
} from '../model/Calendar';

/**
 * 移动校园校历解析（对齐原项目 AcademicCalendarParser）。
 * 输入为已验签/已解包的 JSON 响应对象。
 */
export class CalendarParser {
  private static text(value: Object | undefined | null): string {
    if (value === undefined || value === null) {
      return '';
    }
    return `${value as Object}`.trim();
  }

  private static nullableText(value: Object | undefined | null): string {
    return CalendarParser.text(value);
  }

  private static asRecord(value: Object | undefined | null): Record<string, Object> | null {
    if (value === undefined || value === null || typeof value !== 'object' || Array.isArray(value)) {
      return null;
    }
    return value as Record<string, Object>;
  }

  private static asArray(value: Object | undefined | null): Object[] | null {
    if (value === undefined || value === null || !Array.isArray(value)) {
      return null;
    }
    return value as Object[];
  }

  static toInt(value: Object | undefined | null): number {
    if (value === undefined || value === null || typeof value === 'boolean') {
      return 0;
    }
    if (typeof value === 'number') {
      return Math.floor(value as number);
    }
    const parsed = parseInt(`${value as Object}`, 10);
    return isNaN(parsed) ? 0 : parsed;
  }

  static east8DayFromMs(ms: number): string {
    if (ms <= 0) {
      return '';
    }
    const d = new Date(ms + 8 * 3600 * 1000);
    const y = d.getUTCFullYear();
    const m = d.getUTCMonth() + 1;
    const day = d.getUTCDate();
    if (isNaN(y) || y < 1970) {
      return '';
    }
    return `${y}-${CalendarDateUtil.pad2(m)}-${CalendarDateUtil.pad2(day)}`;
  }

  /** 兼容毫秒时间戳（数字/数字字符串）与 "YYYY-MM-DD ..." 日期字符串，统一返回东八区自然日。 */
  static timestampToDate(value: Object | undefined | null): string {
    if (value === undefined || value === null || typeof value === 'boolean') {
      return '';
    }
    if (typeof value === 'number') {
      return CalendarParser.east8DayFromMs(Math.floor(value as number));
    }
    const raw = `${value as Object}`.trim();
    if (raw.length === 0) {
      return '';
    }
    if (/^\d+$/.test(raw)) {
      const ms = parseInt(raw, 10);
      return CalendarParser.east8DayFromMs(ms);
    }
    const m = /^(\d{4})[-/](\d{1,2})[-/](\d{1,2})/.exec(raw);
    if (m === null || m.length < 4) {
      return '';
    }
    const y = parseInt(m[1], 10);
    const mo = parseInt(m[2], 10);
    const d = parseInt(m[3], 10);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) {
      return '';
    }
    const check = new Date(Date.UTC(y, mo - 1, d));
    if (check.getUTCFullYear() !== y || check.getUTCMonth() !== mo - 1 || check.getUTCDate() !== d) {
      return '';
    }
    return `${y}-${CalendarDateUtil.pad2(mo)}-${CalendarDateUtil.pad2(d)}`;
  }

  static parseTerms(map: Record<string, Object>): CalendarTerm[] {
    if (CalendarParser.toInt(map['msgState']) !== 1) {
      throw new Error('移动校园校历学期目录请求失败');
    }
    const rows = CalendarParser.asArray(map['xnXqList']);
    if (rows === null) {
      throw new Error('校历学期列表格式异常');
    }
    const terms: CalendarTerm[] = [];
    for (const item of rows) {
      const row = CalendarParser.asRecord(item);
      if (row === null) {
        throw new Error('校历学期条目格式异常');
      }
      const academicYear = CalendarParser.text(row['xn']);
      const semester = CalendarParser.toInt(row['xq']);
      if (academicYear.length === 0 || semester < 1) {
        throw new Error('校历学期字段缺失');
      }
      const term = new CalendarTerm(academicYear, semester);
      term.description = CalendarParser.text(row['describe'] !== undefined ? row['describe'] : row['description']);
      const rawStart = row['startTime'];
      if (rawStart !== undefined && rawStart !== null && `${rawStart as Object}`.trim().length > 0) {
        const parsed = CalendarParser.timestampToDate(rawStart);
        if (parsed.length === 0) {
          throw new Error('校历学期开始日期无效');
        }
        term.startDate = parsed;
      }
      const colorRaw = row['colorCode'] !== undefined ? row['colorCode'] : row['color'];
      term.color = CalendarParser.nullableText(colorRaw);
      terms.push(term);
    }
    return terms;
  }

  static parseCalendar(map: Record<string, Object>): CalendarData {
    if (CalendarParser.toInt(map['msgState']) !== 1) {
      throw new Error('移动校园校历请求失败');
    }
    const academicYear = CalendarParser.text(map['xn']);
    const semester = CalendarParser.toInt(map['xq']);
    if (academicYear.length === 0 || semester < 1) {
      throw new Error('校历学年学期字段缺失');
    }
    const weekRows = CalendarParser.asArray(map['schoolTimeList']);
    if (weekRows === null) {
      throw new Error('校历周数据格式异常');
    }
    const weeks: CalendarWeek[] = [];
    for (const item of weekRows) {
      const row = CalendarParser.asRecord(item);
      if (row === null) {
        throw new Error('校历周条目格式异常');
      }
      const week = CalendarParser.toInt(row['zc']);
      const type = CalendarParser.toInt(row['type']);
      const start = CalendarParser.timestampToDate(row['startTime']);
      const end = CalendarParser.timestampToDate(row['endTime']);
      if (week < 1 || (type !== 1 && type !== 2) || start.length === 0 || end.length === 0 || end < start) {
        throw new Error('校历周字段无效');
      }
      const w = new CalendarWeek();
      w.week = week;
      w.startDate = start;
      w.endDate = end;
      w.isHoliday = type === 2;
      w.event = CalendarParser.text(row['event']);
      const colorRaw = row['zCode'] !== undefined ? row['zCode'] : row['colorCode'];
      w.eventColor = CalendarParser.nullableText(colorRaw);
      weeks.push(w);
    }
    weeks.sort((a: CalendarWeek, b: CalendarWeek) => {
      if (a.startDate !== b.startDate) {
        return a.startDate < b.startDate ? -1 : 1;
      }
      return a.week - b.week;
    });

    const events: CalendarEvent[] = [];
    CalendarParser.appendEvents(map['schoolTimeListCommon'], true, events);
    CalendarParser.appendEvents(map['schoolTimeListSpe'], false, events);
    events.sort((a: CalendarEvent, b: CalendarEvent) => {
      if (a.date !== b.date) {
        return a.date < b.date ? -1 : 1;
      }
      return 0;
    });

    const data = new CalendarData();
    data.term = new CalendarTerm(academicYear, semester);
    for (const w of weeks) {
      if (w.week === 1) {
        data.term.startDate = w.startDate;
        break;
      }
    }
    data.weeks = weeks;
    data.events = events;
    return data;
  }

  private static appendEvents(raw: Object | undefined | null, commonHoliday: boolean, out: CalendarEvent[]): void {
    if (raw === undefined || raw === null) {
      return;
    }
    const rows = CalendarParser.asArray(raw);
    if (rows === null) {
      throw new Error('校历事件格式异常');
    }
    for (const item of rows) {
      const row = CalendarParser.asRecord(item);
      if (row === null) {
        throw new Error('校历事件条目格式异常');
      }
      const title = CalendarParser.text(row['event'] !== undefined ? row['event'] : row['title']);
      if (title.length === 0) {
        throw new Error('校历事件字段缺失');
      }
      const sourceType = CalendarParser.toInt(row['type']);
      if (sourceType < 1) {
        throw new Error('校历事件类型无效');
      }
      const date = CalendarParser.timestampToDate(row['date']);
      if (date.length === 0) {
        throw new Error('校历事件日期无效');
      }
      const ev = new CalendarEvent();
      ev.date = date;
      ev.title = title;
      ev.color = CalendarParser.nullableText(row['colorCode']);
      ev.isCommonHoliday = commonHoliday;
      ev.sourceType = sourceType;
      out.push(ev);
    }
  }

  /** 历史学期请求会省略学期描述/开始日期，用学期目录里的信息补齐（同原版 _fetchHistoricalCalendar）。 */
  static overlayTermDirectory(calendar: CalendarData, directoryTerm: CalendarTerm): CalendarData {
    if (directoryTerm.description.length > 0) {
      calendar.term.description = directoryTerm.description;
    }
    if (calendar.term.startDate.length === 0 && directoryTerm.startDate.length > 0) {
      calendar.term.startDate = directoryTerm.startDate;
    }
    if (directoryTerm.color.length > 0) {
      calendar.term.color = directoryTerm.color;
    }
    return calendar;
  }
}