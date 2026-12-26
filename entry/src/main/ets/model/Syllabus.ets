/**
 * 全校排课查询模型，对齐原版 academic_affairs_models.dart 中
 * SyllabusSearchFilters / SyllabusCourseRow / SyllabusScheduleEntry / SyllabusPageData。
 */
export class SyllabusSemesterOption {
  id: string = '';
  label: string = '';
  selected: boolean = false;
}

export class SyllabusSearchFilters {
  lessonNo: string = '';
  courseCode: string = '';
  courseName: string = '';
  courseTypeName: string = '';
  teachClassName: string = '';
  teacherName: string = '';

  copy(): SyllabusSearchFilters {
    const f = new SyllabusSearchFilters();
    f.lessonNo = this.lessonNo;
    f.courseCode = this.courseCode;
    f.courseName = this.courseName;
    f.courseTypeName = this.courseTypeName;
    f.teachClassName = this.teachClassName;
    f.teacherName = this.teacherName;
    return f;
  }

  activeCount(): number {
    let n = 0;
    if (this.lessonNo.length > 0) n++;
    if (this.courseCode.length > 0) n++;
    if (this.courseName.length > 0) n++;
    if (this.courseTypeName.length > 0) n++;
    if (this.teachClassName.length > 0) n++;
    if (this.teacherName.length > 0) n++;
    return n;
  }
}

export class SyllabusScheduleEntry {
  teachers: string = '';
  weekdayLabel: string = '';
  periodText: string = '';
  weeksText: string = '';
  location: string = '';
  rawText: string = '';

  static fromJson(raw: Record<string, Object>): SyllabusScheduleEntry {
    const e = new SyllabusScheduleEntry();
    e.teachers = SyllabusJson.str(raw, 'teachers');
    e.weekdayLabel = SyllabusJson.str(raw, 'weekdayLabel');
    e.periodText = SyllabusJson.str(raw, 'periodText');
    e.weeksText = SyllabusJson.str(raw, 'weeksText');
    e.location = SyllabusJson.str(raw, 'location');
    e.rawText = SyllabusJson.str(raw, 'rawText');
    return e;
  }

  detailText(): string {
    return SyllabusJoin.parts([this.teachers, this.periodText, this.weeksText]);
  }
}

export class SyllabusCourseRow {
  lessonId: string = '';
  courseSequence: string = '';
  courseCode: string = '';
  courseName: string = '';
  category: string = '';
  teachClass: string = '';
  teachers: string = '';
  actualCount: string = '';
  limitCount: string = '';
  credits: string = '';
  periodPerWeek: string = '';
  weekState: string = '';
  language: string = '';
  campus: string = '';
  scheduleEntries: SyllabusScheduleEntry[] = [];

  static fromJson(raw: Record<string, Object>): SyllabusCourseRow {
    const r = new SyllabusCourseRow();
    r.lessonId = SyllabusJson.str(raw, 'lessonId');
    r.courseSequence = SyllabusJson.str(raw, 'courseSequence');
    r.courseCode = SyllabusJson.str(raw, 'courseCode');
    r.courseName = SyllabusJson.str(raw, 'courseName');
    r.category = SyllabusJson.str(raw, 'category');
    r.teachClass = SyllabusJson.str(raw, 'teachClass');
    r.teachers = SyllabusJson.str(raw, 'teachers');
    r.actualCount = SyllabusJson.str(raw, 'actualCount');
    r.limitCount = SyllabusJson.str(raw, 'limitCount');
    r.credits = SyllabusJson.str(raw, 'credits');
    r.periodPerWeek = SyllabusJson.str(raw, 'periodPerWeek');
    r.weekState = SyllabusJson.str(raw, 'weekState');
    r.language = SyllabusJson.str(raw, 'language');
    r.campus = SyllabusJson.str(raw, 'campus');
    const entries = raw['scheduleEntries'];
    if (Array.isArray(entries)) {
      for (const item of entries as Object[]) {
        if (item !== null && typeof item === 'object') {
          r.scheduleEntries.push(SyllabusScheduleEntry.fromJson(item as Record<string, Object>));
        }
      }
    }
    return r;
  }

  title(): string {
    return this.courseName.length > 0 ? this.courseName : this.courseSequence;
  }

  sequenceLine(): string {
    return SyllabusJoin.parts([this.courseSequence, this.courseCode]);
  }

  subtitleLine(): string {
    return SyllabusJoin.parts([this.category, this.teachClass, this.teachers, this.language, this.campus]);
  }

  metaLine(): string {
    const actual = this.actualCount.length > 0 ? this.actualCount : '—';
    const limit = this.limitCount.length > 0 ? this.limitCount : '—';
    const credits = this.credits.length > 0 ? this.credits : '—';
    return SyllabusJoin.parts([
      `实际 ${actual}`,
      `上限 ${limit}`,
      `${credits} 学分`,
      this.periodPerWeek,
      this.weekState
    ]);
  }
}

export class SyllabusPageData {
  pageNo: number = 1;
  pageSize: number = 20;
  total: number = 0;
  hasMore: boolean = false;
  rows: SyllabusCourseRow[] = [];
}

export class SyllabusJson {
  static str(raw: Record<string, Object>, key: string): string {
    const v = raw[key];
    return typeof v === 'string' ? v as string : '';
  }

  static num(raw: Record<string, Object>, key: string): number {
    const v = raw[key];
    return typeof v === 'number' ? v as number : 0;
  }

  static bool(raw: Record<string, Object>, key: string): boolean {
    return raw[key] === true;
  }
}

export class SyllabusJoin {
  static parts(values: string[]): string {
    const out: string[] = [];
    for (const v of values) {
      const t = v.trim();
      if (t.length > 0) {
        out.push(t);
      }
    }
    return out.join(' · ');
  }
}

/**
 * 学期排序：与 academic_schedule_utils.dart 的 academicSemestersNewestFirst 对齐。
 * 先比较起始学年（降序），再比较学期序号（秋=1、春=2，降序），最后按标签/id 降序。
 */
export function sortSemestersNewestFirst(options: SyllabusSemesterOption[]): SyllabusSemesterOption[] {
  const result = options.slice();
  result.sort((left: SyllabusSemesterOption, right: SyllabusSemesterOption): number => {
    const ly = semesterYear(left.label);
    const ry = semesterYear(right.label);
    if (ly !== null || ry !== null) {
      if (ly === null) return 1;
      if (ry === null) return -1;
      if (ry !== ly) return ry - ly;
    }
    const lt = semesterTerm(left.label);
    const rt = semesterTerm(right.label);
    if (lt !== null || rt !== null) {
      if (lt === null) return 1;
      if (rt === null) return -1;
      if (rt !== lt) return rt - lt;
    }
    if (right.label !== left.label) {
      return right.label > left.label ? 1 : -1;
    }
    if (right.id !== left.id) {
      return right.id > left.id ? 1 : -1;
    }
    return 0;
  });
  return result;
}

function semesterYear(label: string): number | null {
  const m = label.match(/(\d{4})(?:\s*[-－—–]\s*\d{4})?/);
  if (m === null) {
    return null;
  }
  const n = Number.parseInt(m[1], 10);
  return Number.isNaN(n) ? null : n;
}

function semesterTerm(label: string): number | null {
  if (new RegExp('秋(?:季)?学期').test(label)) {
    return 1;
  }
  if (new RegExp('春(?:季)?学期').test(label)) {
    return 2;
  }
  const m = label.match(/(?:第\s*)?([0-9]+|[一二三四五六七八九十])\s*学期/);
  if (m === null) {
    return null;
  }
  const token = m[1];
  if (new RegExp('^[0-9]+$').test(token)) {
    const n = Number.parseInt(token, 10);
    return Number.isNaN(n) ? null : n;
  }
  const idx = '一二三四五六七八九十'.indexOf(token);
  return idx >= 0 ? idx + 1 : null;
}