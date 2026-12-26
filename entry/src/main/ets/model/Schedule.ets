/**
 * 课表数据模型（对齐原版 academic_affairs_models.dart 的
 * AcademicPersonalSchedule / AcademicPersonalScheduleEntry / AcademicSemesterOption）。
 */
export class SemesterOption {
  id: string;
  label: string;
  selected: boolean;

  constructor(id: string = '', label: string = '', selected: boolean = false) {
    this.id = id;
    this.label = label;
    this.selected = selected;
  }

  toJson(): Record<string, Object> {
    const obj: Record<string, Object> = {};
    obj['id'] = this.id;
    obj['label'] = this.label;
    obj['selected'] = this.selected;
    return obj;
  }

  static fromJson(raw: Record<string, Object>): SemesterOption {
    const id = ScheduleJson.str(raw, 'id').trim();
    const label = ScheduleJson.str(raw, 'label').trim();
    const selected = raw['selected'] === true;
    return new SemesterOption(id, label, selected);
  }
}

export class ScheduleEntry {
  sourceId: string;
  courseSequence: string;
  courseCode: string;
  courseName: string;
  teacher: string;
  location: string;
  weekday: number;
  startPeriod: number;
  endPeriod: number;
  weeksText: string;
  weeks: number[];
  practiceWeeks: number[];

  constructor() {
    this.sourceId = '';
    this.courseSequence = '';
    this.courseCode = '';
    this.courseName = '';
    this.teacher = '';
    this.location = '';
    this.weekday = 1;
    this.startPeriod = 1;
    this.endPeriod = 1;
    this.weeksText = '';
    this.weeks = [];
    this.practiceWeeks = [];
  }

  displayName(): string {
    return this.courseName.length > 0 ? this.courseName : this.courseSequence;
  }

  isVisibleInWeek(week: number): boolean {
    if (this.weeks.length === 0 && this.practiceWeeks.length === 0) {
      return true;
    }
    return this.weeks.indexOf(week) >= 0 || this.practiceWeeks.indexOf(week) >= 0;
  }

  toJson(): Record<string, Object> {
    const obj: Record<string, Object> = {};
    obj['sourceId'] = this.sourceId;
    obj['courseSequence'] = this.courseSequence;
    obj['courseCode'] = this.courseCode;
    obj['courseName'] = this.courseName;
    obj['teacher'] = this.teacher;
    obj['location'] = this.location;
    obj['weekday'] = this.weekday;
    obj['startPeriod'] = this.startPeriod;
    obj['endPeriod'] = this.endPeriod;
    obj['weeksText'] = this.weeksText;
    obj['weeks'] = this.weeks;
    obj['practiceWeeks'] = this.practiceWeeks;
    return obj;
  }

  static fromJson(raw: Record<string, Object>): ScheduleEntry {
    const e = new ScheduleEntry();
    e.sourceId = ScheduleJson.str(raw, 'sourceId');
    e.courseSequence = ScheduleJson.str(raw, 'courseSequence');
    e.courseCode = ScheduleJson.str(raw, 'courseCode');
    e.courseName = ScheduleJson.str(raw, 'courseName');
    e.teacher = ScheduleJson.str(raw, 'teacher');
    e.location = ScheduleJson.str(raw, 'location');
    e.weekday = ScheduleJson.int(raw, 'weekday', 1);
    e.startPeriod = ScheduleJson.int(raw, 'startPeriod', 1);
    e.endPeriod = ScheduleJson.int(raw, 'endPeriod', 1);
    e.weeksText = ScheduleJson.str(raw, 'weeksText');
    e.weeks = ScheduleJson.intList(raw, 'weeks');
    e.practiceWeeks = ScheduleJson.intList(raw, 'practiceWeeks');
    return e;
  }
}

export class PersonalSchedule {
  semesterId: string;
  semesterLabel: string;
  entries: ScheduleEntry[];
  maxWeek: number;
  fetchedAt: string;

  constructor() {
    this.semesterId = '';
    this.semesterLabel = '';
    this.entries = [];
    this.maxWeek = 26;
    this.fetchedAt = '';
  }

  toJson(): Record<string, Object> {
    const obj: Record<string, Object> = {};
    obj['semesterId'] = this.semesterId;
    obj['semesterLabel'] = this.semesterLabel;
    const list: Record<string, Object>[] = [];
    for (const entry of this.entries) {
      list.push(entry.toJson());
    }
    obj['entries'] = list;
    obj['maxWeek'] = this.maxWeek;
    obj['fetchedAt'] = this.fetchedAt;
    return obj;
  }

  static fromJson(raw: Record<string, Object>): PersonalSchedule {
    const s = new PersonalSchedule();
    s.semesterId = ScheduleJson.str(raw, 'semesterId');
    s.semesterLabel = ScheduleJson.str(raw, 'semesterLabel');
    const entriesRaw = raw['entries'];
    if (Array.isArray(entriesRaw)) {
      const list = entriesRaw as Object[];
      for (const item of list) {
        if (item !== null && typeof item === 'object' && !Array.isArray(item)) {
          s.entries.push(ScheduleEntry.fromJson(item as Record<string, Object>));
        }
      }
    }
    s.maxWeek = ScheduleJson.int(raw, 'maxWeek', 26);
    s.fetchedAt = ScheduleJson.str(raw, 'fetchedAt');
    return s;
  }

  entriesForWeek(week: number): ScheduleEntry[] {
    const out: ScheduleEntry[] = [];
    for (const e of this.entries) {
      if (e.isVisibleInWeek(week)) {
        out.push(e);
      }
    }
    return out;
  }
}

/** 对齐原版 cleanScheduleLocation：去掉每个地点片段开头的 * 标记（如 *WX2308 -> WX2308）。 */
export function cleanScheduleLocation(value: string): string {
  const parts = value.split(' / ');
  const out: string[] = [];
  for (const raw of parts) {
    let part = raw.trim();
    while (part.startsWith('*') || part.startsWith('＊')) {
      part = part.substring(1).trim();
    }
    if (part.length > 0) {
      out.push(part);
    }
  }
  return out.join(' / ');
}

export class ScheduleJson {
  static str(raw: Record<string, Object>, key: string): string {
    const v = raw[key];
    if (v === undefined || v === null) {
      return '';
    }
    if (typeof v === 'string') {
      return v as string;
    }
    if (typeof v === 'boolean' || typeof v === 'number') {
      return `${v as Object}`;
    }
    return '';
  }

  static int(raw: Record<string, Object>, key: string, fallback: number): number {
    const v = raw[key];
    if (typeof v === 'number') {
      return Math.floor(v as number);
    }
    if (typeof v === 'string') {
      const n = parseInt(v as string, 10);
      if (!isNaN(n)) {
        return n;
      }
    }
    return fallback;
  }

  static intList(raw: Record<string, Object>, key: string): number[] {
    const out: number[] = [];
    const v = raw[key];
    if (!Array.isArray(v)) {
      return out;
    }
    for (const item of v as Object[]) {
      if (typeof item === 'number') {
        out.push(Math.floor(item as number));
      } else if (typeof item === 'string') {
        const n = parseInt(item as string, 10);
        if (!isNaN(n)) {
          out.push(n);
        }
      }
    }
    return out;
  }
}