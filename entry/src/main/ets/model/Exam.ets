/** 考试安排模型，对齐原版 academic_affairs_models.dart 中 AcademicExam 及选项类型。 */
export class ExamSemesterOption {
  id: string = '';
  label: string = '';
  selected: boolean = false;

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['id'] = this.id;
    o['label'] = this.label;
    o['selected'] = this.selected;
    return o;
  }

  static fromJson(raw: Record<string, Object>): ExamSemesterOption {
    const o = new ExamSemesterOption();
    o.id = ExamJson.str(raw, 'id');
    o.label = ExamJson.str(raw, 'label');
    o.selected = raw['selected'] === true;
    return o;
  }
}

export class ExamBatchOption {
  id: string = '';
  label: string = '';
  selected: boolean = false;

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['id'] = this.id;
    o['label'] = this.label;
    o['selected'] = this.selected;
    return o;
  }

  static fromJson(raw: Record<string, Object>): ExamBatchOption {
    const o = new ExamBatchOption();
    o.id = ExamJson.str(raw, 'id');
    o.label = ExamJson.str(raw, 'label');
    o.selected = raw['selected'] === true;
    return o;
  }
}

export class AcademicExam {
  courseSequence: string = '';
  courseName: string = '';
  examType: string = '';
  examDate: string = '';
  arrangement: string = '';
  location: string = '';
  seat: string = '';
  status: string = '';
  note: string = '';

  isScheduled(): boolean {
    return this.examDate.length > 0 && this.examDate.indexOf('未安排') < 0 &&
      this.arrangement.length > 0 && this.arrangement.indexOf('未安排') < 0;
  }

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['courseSequence'] = this.courseSequence;
    o['courseName'] = this.courseName;
    o['examType'] = this.examType;
    o['examDate'] = this.examDate;
    o['arrangement'] = this.arrangement;
    o['location'] = this.location;
    o['seat'] = this.seat;
    o['status'] = this.status;
    o['note'] = this.note;
    return o;
  }

  static fromJson(raw: Record<string, Object>): AcademicExam {
    const e = new AcademicExam();
    e.courseSequence = ExamJson.str(raw, 'courseSequence');
    e.courseName = ExamJson.str(raw, 'courseName');
    e.examType = ExamJson.str(raw, 'examType');
    e.examDate = ExamJson.str(raw, 'examDate');
    e.arrangement = ExamJson.str(raw, 'arrangement');
    e.location = ExamJson.str(raw, 'location');
    e.seat = ExamJson.str(raw, 'seat');
    e.status = ExamJson.str(raw, 'status');
    e.note = ExamJson.str(raw, 'note');
    return e;
  }
}

export class ExamJson {
  static str(raw: Record<string, Object>, key: string): string {
    const v = raw[key];
    if (v === undefined || v === null) {
      return '';
    }
    if (typeof v === 'string') {
      return (v as string).trim();
    }
    if (typeof v === 'number' || typeof v === 'boolean') {
      return `${v as Object}`;
    }
    return '';
  }
}

export class ExamDateUtil {
  /** 解析考试日期（支持 2027-01-05 / 2027年1月5日 / 2027/1/5 等）。 */
  static parseDate(text: string): Date | null {
    const m = text.match(/(\d{4})\D+(\d{1,2})\D+(\d{1,2})/);
    if (m === null) {
      return null;
    }
    const y = Number(m[1]);
    const mo = Number(m[2]);
    const d = Number(m[3]);
    if (isNaN(y) || isNaN(mo) || isNaN(d) || mo < 1 || mo > 12 || d < 1 || d > 31) {
      return null;
    }
    return new Date(y, mo - 1, d);
  }

  static start(exam: AcademicExam, requireExplicitTime: boolean): Date | null {
    if (!exam.isScheduled()) {
      return null;
    }
    const date = ExamDateUtil.parseDate(exam.examDate);
    if (date === null) {
      return null;
    }
    const m = exam.arrangement.match(/(\d{1,2}):(\d{2})/);
    if (m === null) {
      return requireExplicitTime ? null : new Date(date.getFullYear(), date.getMonth(), date.getDate());
    }
    const hour = Number(m[1]);
    const minute = Number(m[2]);
    if (isNaN(hour) || isNaN(minute) || hour > 23 || minute > 59) {
      return null;
    }
    return new Date(date.getFullYear(), date.getMonth(), date.getDate(), hour, minute);
  }

  static end(exam: AcademicExam, start: Date): Date {
    const m = exam.arrangement.match(/(\d{1,2}):(\d{2})\s*[-~～—–－至]+\s*(\d{1,2}):(\d{2})/);
    if (m !== null) {
      const hour = Number(m[3]);
      const minute = Number(m[4]);
      if (!isNaN(hour) && !isNaN(minute) && hour < 24 && minute < 60) {
        const end = new Date(start.getFullYear(), start.getMonth(), start.getDate(), hour, minute);
        if (end.getTime() > start.getTime()) {
          return end;
        }
      }
    }
    return new Date(start.getFullYear(), start.getMonth(), start.getDate() + 1);
  }
}