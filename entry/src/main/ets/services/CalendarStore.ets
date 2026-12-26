import { Prefs } from '../common/Prefs';
import {
  CalendarData,
  CalendarDataJson,
  CalendarDataUtil,
  CalendarEventJson,
  CalendarTerm,
  CalendarTermJson,
  CalendarWeekJson
} from '../model/Calendar';

const KEY_TERMS: string = 'calendar_terms_v1';
const KEY_CURRENT: string = 'calendar_current_v1';
const KEY_FETCHED_AT: string = 'calendar_fetched_at_v1';
const KEY_DATA_PREFIX: string = 'calendar_data_v1_';

/**
 * 校历本地缓存（对齐原版 30 天持久缓存思路）：
 * 学期目录 + 当前学期校历 + 各历史学期校历分别落盘，离线也能查看最近一次数据。
 */
export class CalendarStore {
  static loadTerms(): CalendarTerm[] {
    const raw = Prefs.getString(KEY_TERMS, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as Object;
      if (!Array.isArray(arr)) {
        return [];
      }
      const out: CalendarTerm[] = [];
      for (const item of arr as Object[]) {
        if (item === null || typeof item !== 'object' || Array.isArray(item)) {
          continue;
        }
        const j = item as Record<string, Object>;
        const ay = j['academicYear'];
        const semObj = j['semester'];
        const ayText = ay === undefined || ay === null ? '' : `${ay as Object}`.trim();
        const sem = typeof semObj === 'number' ? semObj as number : parseInt(`${semObj ?? '0'}`, 10);
        if (ayText.length === 0 || isNaN(sem) || sem < 1) {
          continue;
        }
        const term = new CalendarTerm(ayText, sem);
        const desc = j['description'];
        const start = j['startDate'];
        const color = j['color'];
        term.description = desc === undefined || desc === null ? '' : `${desc as Object}`;
        term.startDate = start === undefined || start === null ? '' : `${start as Object}`;
        term.color = color === undefined || color === null ? '' : `${color as Object}`;
        out.push(term);
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  static saveTerms(terms: CalendarTerm[]): void {
    const list: CalendarTermJson[] = [];
    for (const t of terms) {
      const j = new CalendarTermJson();
      j.academicYear = t.academicYear;
      j.semester = t.semester;
      j.description = t.description;
      j.startDate = t.startDate;
      j.color = t.color;
      list.push(j);
    }
    Prefs.putString(KEY_TERMS, JSON.stringify(list));
  }

  private static decodeData(raw: string): CalendarData | null {
    if (raw.length === 0) {
      return null;
    }
    try {
      const parsed = JSON.parse(raw) as CalendarDataJson;
      if (parsed === null || parsed === undefined) {
        return null;
      }
      if (Array.isArray(parsed.weeks)) {
        const fixedWeeks: CalendarWeekJson[] = [];
        for (const w of parsed.weeks) {
          if (w !== null && w !== undefined) {
            fixedWeeks.push(w);
          }
        }
        parsed.weeks = fixedWeeks;
      }
      if (Array.isArray(parsed.events)) {
        const fixedEvents: CalendarEventJson[] = [];
        for (const e of parsed.events) {
          if (e !== null && e !== undefined) {
            fixedEvents.push(e);
          }
        }
        parsed.events = fixedEvents;
      }
      return CalendarDataUtil.fromJson(parsed);
    } catch (e) {
      return null;
    }
  }

  private static encodeData(data: CalendarData): string {
    return JSON.stringify(CalendarDataUtil.toJson(data));
  }

  private static dataKey(xn: string, xq: number): string {
    return `${KEY_DATA_PREFIX}${xn}_${xq}`;
  }

  static loadCurrent(): CalendarData | null {
    const current = CalendarStore.decodeData(Prefs.getString(KEY_CURRENT, ''));
    if (current === null) {
      return null;
    }
    const byTerm = CalendarStore.loadTermData(current.term.academicYear, current.term.semester);
    return byTerm !== null ? byTerm : current;
  }

  static saveCurrent(data: CalendarData): void {
    const encoded = CalendarStore.encodeData(data);
    Prefs.putString(KEY_CURRENT, encoded);
    Prefs.putString(CalendarStore.dataKey(data.term.academicYear, data.term.semester), encoded);
    Prefs.putString(KEY_FETCHED_AT, `${Date.now()}`);
  }

  static loadTermData(xn: string, xq: number): CalendarData | null {
    return CalendarStore.decodeData(Prefs.getString(CalendarStore.dataKey(xn, xq), ''));
  }

  static saveTermData(data: CalendarData): void {
    Prefs.putString(CalendarStore.dataKey(data.term.academicYear, data.term.semester), CalendarStore.encodeData(data));
  }

  static fetchedAt(): number {
    const raw = Prefs.getString(KEY_FETCHED_AT, '');
    const n = parseInt(raw, 10);
    return isNaN(n) ? 0 : n;
  }

  static clear(): void {
    const terms = CalendarStore.loadTerms();
    Prefs.remove(KEY_TERMS);
    Prefs.remove(KEY_CURRENT);
    Prefs.remove(KEY_FETCHED_AT);
    for (const t of terms) {
      Prefs.remove(CalendarStore.dataKey(t.academicYear, t.semester));
    }
  }
}