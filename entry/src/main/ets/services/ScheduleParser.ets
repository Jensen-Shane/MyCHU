import { PersonalSchedule, ScheduleEntry, ScheduleJson } from '../model/Schedule';

/**
 * 树维（Supwisdom）EAMS 课表解析器，逐行对齐原版
 * lib/apps/academic_web/shuwei_schedule_parser.dart 的 ShuweiScheduleParser。
 */
class ShuweiActivity {
  sourceId: string = '';
  courseSequence: string = '';
  courseCode: string = '';
  courseName: string = '';
  teacher: string = '';
  location: string = '';
  weeks: number[] = [];
  weeksText: string = '';
}

class ShuweiGroup {
  weekday: number;
  activity: ShuweiActivity;
  periods: number[] = [];

  constructor(weekday: number, activity: ShuweiActivity) {
    this.weekday = weekday;
    this.activity = activity;
  }

  toEntries(): ScheduleEntry[] {
    const sorted = this.periods.slice();
    sorted.sort((a: number, b: number) => a - b);
    const entries: ScheduleEntry[] = [];
    if (sorted.length === 0) {
      return entries;
    }
    let start = sorted[0];
    let end = start;
    let segmentIndex = 0;
    for (let i = 1; i < sorted.length; i++) {
      const period = sorted[i];
      if (period === end + 1) {
        end = period;
        continue;
      }
      entries.push(this.buildEntry(start, end, segmentIndex));
      segmentIndex++;
      start = period;
      end = period;
    }
    entries.push(this.buildEntry(start, end, segmentIndex));
    return entries;
  }

  private buildEntry(startPeriod: number, endPeriod: number, segmentIndex: number): ScheduleEntry {
    const e = new ScheduleEntry();
    e.sourceId = `${this.activity.sourceId}:weekday:${this.weekday}:segment:${segmentIndex}`;
    e.courseSequence = this.activity.courseSequence;
    e.courseCode = this.activity.courseCode;
    e.courseName = this.activity.courseName;
    e.teacher = this.activity.teacher;
    e.location = this.activity.location;
    e.weekday = this.weekday;
    e.startPeriod = startPeriod;
    e.endPeriod = endPeriod;
    e.weeksText = this.activity.weeksText;
    e.weeks = this.activity.weeks;
    e.practiceWeeks = [];
    return e;
  }
}

class CourseIdentity {
  name: string;
  code: string;

  constructor(name: string, code: string) {
    this.name = name;
    this.code = code;
  }
}

export class ScheduleParser {
  private static readonly PREFIX_MARKER: string = "index.js');";

  static parse(source: string, semesterId: string = '', semesterLabel: string = ''): PersonalSchedule {
    let normalized = source.trim();
    const marker = normalized.indexOf(ScheduleParser.PREFIX_MARKER);
    if (marker >= 0) {
      normalized = normalized.substring(marker + ScheduleParser.PREFIX_MARKER.length);
    }
    if (normalized.length === 0) {
      throw new Error('当前页面未检测到树维课表数据');
    }
    let root: Record<string, Object> = {};
    try {
      let decoded: Object = JSON.parse(normalized) as Object;
      if (typeof decoded === 'string') {
        decoded = JSON.parse(decoded as string) as Object;
      }
      if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
        throw new Error('root not object');
      }
      root = decoded as Record<string, Object>;
    } catch (e) {
      throw new Error('树维课表数据格式无法识别');
    }
    const rawActivitiesObj = root['activities'];
    const rawActivities: Object[] | null = Array.isArray(rawActivitiesObj) ? (rawActivitiesObj as Object[]) : null;
    const slotCount = rawActivities !== null ? rawActivities.length : 0;
    const unitCount = ScheduleParser.unitCount(root, slotCount);
    return ScheduleParser.parseActivityGrid(unitCount, rawActivities, semesterId, semesterLabel);
  }

  private static unitCount(root: Record<string, Object>, slotCount: number): number {
    const explicit = ScheduleJson.int(root, 'unitCount', -1);
    if (explicit > 0) {
      return explicit;
    }
    if (slotCount > 0 && slotCount % 7 === 0) {
      return Math.floor(slotCount / 7);
    }
    const total = ScheduleJson.int(root, 'unitCounts', -1);
    if (total > 0 && total % 7 === 0) {
      return Math.floor(total / 7);
    }
    return 0;
  }

  private static parseActivityGrid(unitCount: number, rawActivities: Object[] | null,
    semesterId: string, semesterLabel: string): PersonalSchedule {
    if (rawActivities === null) {
      throw new Error('树维课表数据缺少课程活动');
    }
    if (unitCount < 1 || unitCount > 24) {
      throw new Error('树维课表节次数据无效');
    }
    const groups: Map<string, ShuweiGroup> = new Map<string, ShuweiGroup>();
    for (let index = 0; index < rawActivities.length; index++) {
      const weekday = Math.floor(index / unitCount) + 1;
      if (weekday > 7) {
        break;
      }
      const period = index % unitCount + 1;
      const rawCell = rawActivities[index];
      if (!Array.isArray(rawCell)) {
        continue;
      }
      const seenInCell: Set<string> = new Set<string>();
      for (const rawActivity of rawCell as Object[]) {
        const activity = ScheduleParser.activity(rawActivity);
        if (activity === null) {
          continue;
        }
        const key = ScheduleParser.groupKey(weekday, activity);
        if (seenInCell.has(key)) {
          continue;
        }
        seenInCell.add(key);
        let group = groups.get(key);
        if (group === undefined) {
          group = new ShuweiGroup(weekday, activity);
          groups.set(key, group);
        }
        if (group.periods.indexOf(period) < 0) {
          group.periods.push(period);
        }
      }
    }

    const schedule = new PersonalSchedule();
    schedule.semesterId = semesterId.trim();
    schedule.semesterLabel = semesterLabel.trim();
    schedule.maxWeek = 26;
    schedule.fetchedAt = new Date().toISOString();
    if (groups.size === 0) {
      return schedule;
    }

    const entries: ScheduleEntry[] = [];
    groups.forEach((group: ShuweiGroup) => {
      for (const e of group.toEntries()) {
        entries.push(e);
      }
    });
    entries.sort((a: ScheduleEntry, b: ScheduleEntry) => {
      if (a.weekday !== b.weekday) {
        return a.weekday - b.weekday;
      }
      if (a.startPeriod !== b.startPeriod) {
        return a.startPeriod - b.startPeriod;
      }
      return a.courseSequence.localeCompare(b.courseSequence);
    });

    let maxWeek = 26;
    for (const entry of entries) {
      for (const w of entry.weeks) {
        if (w > maxWeek) {
          maxWeek = w > 53 ? 53 : w;
        }
      }
      for (const w of entry.practiceWeeks) {
        if (w > maxWeek) {
          maxWeek = w > 53 ? 53 : w;
        }
      }
    }
    schedule.entries = entries;
    schedule.maxWeek = maxWeek;
    return schedule;
  }

  private static activity(raw: Object): ShuweiActivity | null {
    if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
      return null;
    }
    const data = raw as Record<string, Object>;
    const rawCourseName = ScheduleJson.str(data, 'courseName').trim();
    const courseId = ScheduleJson.str(data, 'courseId').trim();
    const lessonNo = ScheduleJson.str(data, 'lessonNo').trim();
    const courseSequence = lessonNo.length > 0 ? lessonNo : rawCourseName;
    if (rawCourseName.length === 0 && courseSequence.length === 0) {
      return null;
    }
    const identity = ScheduleParser.normalizeCourseIdentity(rawCourseName, lessonNo, courseSequence);
    const weeks = ScheduleParser.parseWeeks(ScheduleJson.str(data, 'vaildWeeks'));
    const teacher = ScheduleJson.str(data, 'teacherName').trim();
    let location = ScheduleJson.str(data, 'roomName').trim();
    if (location.length === 0) {
      location = ScheduleJson.str(data, 'roomId').trim();
    }
    const a = new ShuweiActivity();
    a.sourceId = ScheduleParser.sourceId(data, courseSequence, courseId, rawCourseName, teacher, location, weeks);
    a.courseSequence = courseSequence;
    a.courseCode = identity.code;
    a.courseName = identity.name;
    a.teacher = teacher;
    a.location = location;
    a.weeks = weeks;
    a.weeksText = ScheduleParser.weeksText(weeks);
    return a;
  }

  private static sourceId(data: Record<string, Object>, courseSequence: string, courseId: string,
    courseName: string, teacher: string, location: string, weeks: number[]): string {
    const fields: string[] = ['activityId', 'arrangementId', 'taskId', 'lessonId', 'id'];
    for (const field of fields) {
      const value = ScheduleJson.str(data, field).trim();
      if (value.length > 0) {
        return `shuwei:${field}:${value}`;
      }
    }
    const sortedWeeks = weeks.slice();
    sortedWeeks.sort((a: number, b: number) => a - b);
    const parts: Object[] = [courseId, courseSequence, courseName, teacher, location, sortedWeeks];
    return `shuwei:fallback:${JSON.stringify(parts)}`;
  }

  private static groupKey(weekday: number, a: ShuweiActivity): string {
    return [weekday, a.courseSequence, a.courseCode, a.courseName, a.teacher, a.location,
      a.weeks.join(',')].join('\u0000');
  }

  private static parseWeeks(raw: string): number[] {
    const value = raw.trim();
    if (value.length === 0) {
      return [];
    }
    if (/^[01]+$/.test(value)) {
      const weeks: number[] = [];
      // Supwisdom reserves bit 0; bit N represents teaching week N.
      for (let index = 1; index < value.length; index++) {
        if (value.charCodeAt(index) === 49) {
          weeks.push(index);
        }
      }
      return weeks;
    }
    const set: Set<number> = new Set<number>();
    const matches = value.match(/\d+/g);
    if (matches !== null) {
      for (const m of matches) {
        const week = parseInt(m, 10);
        if (!isNaN(week) && week > 0 && week <= 53) {
          set.add(week);
        }
      }
    }
    const result: number[] = [];
    set.forEach((w: number) => {
      result.push(w);
    });
    result.sort((a: number, b: number) => a - b);
    return result;
  }

  private static weeksText(weeks: number[]): string {
    if (weeks.length === 0) {
      return '';
    }
    const ranges: string[] = [];
    let start = weeks[0];
    let end = start;
    for (let i = 1; i < weeks.length; i++) {
      const week = weeks[i];
      if (week === end + 1) {
        end = week;
        continue;
      }
      ranges.push(start === end ? `${start}周` : `${start}-${end}周`);
      start = week;
      end = week;
    }
    ranges.push(start === end ? `${start}周` : `${start}-${end}周`);
    return ranges.join('、');
  }

  /**
   * 对齐原版 normalizeScheduleCourseIdentity：只剥掉末尾括号中与课序号/课程代码
   * 完全一致的片段，不破坏“高等数学（微积分）”这类正常名称。
   */
  static normalizeCourseIdentity(courseName: string, courseCode: string, courseSequence: string): CourseIdentity {
    const rawName = courseName.trim();
    const rawCode = courseCode.trim();
    const sequence = courseSequence.trim();
    const knownCodes: Set<string> = new Set<string>();
    if (rawCode.length > 0) {
      knownCodes.add(rawCode);
    }
    if (sequence.length > 0) {
      knownCodes.add(sequence);
    }
    const codePattern = /^[^（）()]+[（(]([^（）()]+)[）)]$/;
    const values: string[] = [rawCode, sequence];
    for (const value of values) {
      const m = codePattern.exec(value);
      if (m !== null && m.length > 1) {
        const inner = m[1].trim();
        if (inner.length > 0) {
          knownCodes.add(inner);
        }
      }
    }

    let suffix = '';
    let suffixStart = -1;
    const trailing = /\s*[（(]\s*([^（）()]+?)\s*[）)]\s*$/.exec(rawName);
    if (trailing !== null && trailing.length > 1) {
      const candidate = trailing[1].trim();
      if (candidate.length > 0 && knownCodes.has(candidate)) {
        suffix = candidate;
        suffixStart = trailing.index;
      }
    }
    const normalizedName = suffixStart < 0 ? rawName : rawName.substring(0, suffixStart).trim();
    let normalizedCode = rawCode;
    if (suffix.length > 0 && sequence === suffix) {
      normalizedCode = sequence;
    } else if (normalizedCode.length === 0 && suffix.length > 0) {
      normalizedCode = suffix;
    } else if (normalizedCode.length === 0 && sequence.length > 0 && sequence !== rawName) {
      normalizedCode = sequence;
    }
    return new CourseIdentity(normalizedName, normalizedCode);
  }
}