/** 成绩数据模型，对齐原版 academic_affairs_models.dart 中成绩相关类型。 */
export class EnrollmentSummary {
  courseCount: string = '';
  totalCredits: string = '';
  averageGpa: string = '';

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['courseCount'] = this.courseCount;
    o['totalCredits'] = this.totalCredits;
    o['averageGpa'] = this.averageGpa;
    return o;
  }

  static fromJson(raw: Record<string, Object>): EnrollmentSummary {
    const s = new EnrollmentSummary();
    s.courseCount = GradeJson.str(raw, 'courseCount');
    s.totalCredits = GradeJson.str(raw, 'totalCredits');
    s.averageGpa = GradeJson.str(raw, 'averageGpa');
    return s;
  }
}

export class TermSummary {
  academicYear: string = '';
  semester: string = '';
  courseCount: string = '';
  totalCredits: string = '';
  averageGpa: string = '';

  label(): string {
    return `${this.academicYear} ${this.semester}`.trim();
  }

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['academicYear'] = this.academicYear;
    o['semester'] = this.semester;
    o['courseCount'] = this.courseCount;
    o['totalCredits'] = this.totalCredits;
    o['averageGpa'] = this.averageGpa;
    return o;
  }

  static fromJson(raw: Record<string, Object>): TermSummary {
    const s = new TermSummary();
    s.academicYear = GradeJson.str(raw, 'academicYear');
    s.semester = GradeJson.str(raw, 'semester');
    s.courseCount = GradeJson.str(raw, 'courseCount');
    s.totalCredits = GradeJson.str(raw, 'totalCredits');
    s.averageGpa = GradeJson.str(raw, 'averageGpa');
    return s;
  }
}

export class CourseGrade {
  scope: string = 'major';
  term: string = '';
  courseCode: string = '';
  courseSequence: string = '';
  courseName: string = '';
  category: string = '';
  credit: string = '';
  midtermScore: string = '';
  finalExamScore: string = '';
  usualScore: string = '';
  totalScore: string = '';
  labScore: string = '';
  finalScore: string = '';
  gradePoint: string = '';
  makeupScore: string = '';
  retakeStatus: string = '';
  teacher: string = '';
  scoreSystem: string = '';
  note: string = '';

  displayScore(): string {
    if (this.finalScore.length > 0) {
      return this.finalScore;
    }
    if (this.totalScore.length > 0) {
      return this.totalScore;
    }
    return '';
  }

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['scope'] = this.scope;
    o['term'] = this.term;
    o['courseCode'] = this.courseCode;
    o['courseSequence'] = this.courseSequence;
    o['courseName'] = this.courseName;
    o['category'] = this.category;
    o['credit'] = this.credit;
    o['midtermScore'] = this.midtermScore;
    o['finalExamScore'] = this.finalExamScore;
    o['usualScore'] = this.usualScore;
    o['totalScore'] = this.totalScore;
    o['labScore'] = this.labScore;
    o['finalScore'] = this.finalScore;
    o['gradePoint'] = this.gradePoint;
    o['makeupScore'] = this.makeupScore;
    o['retakeStatus'] = this.retakeStatus;
    o['teacher'] = this.teacher;
    o['scoreSystem'] = this.scoreSystem;
    o['note'] = this.note;
    return o;
  }

  static fromJson(raw: Record<string, Object>): CourseGrade {
    const g = new CourseGrade();
    g.scope = GradeJson.str(raw, 'scope');
    if (g.scope.length === 0) {
      g.scope = 'major';
    }
    g.term = GradeJson.str(raw, 'term');
    g.courseCode = GradeJson.str(raw, 'courseCode');
    g.courseSequence = GradeJson.str(raw, 'courseSequence');
    g.courseName = GradeJson.str(raw, 'courseName');
    g.category = GradeJson.str(raw, 'category');
    g.credit = GradeJson.str(raw, 'credit');
    g.midtermScore = GradeJson.str(raw, 'midtermScore');
    g.finalExamScore = GradeJson.str(raw, 'finalExamScore');
    g.usualScore = GradeJson.str(raw, 'usualScore');
    g.totalScore = GradeJson.str(raw, 'totalScore');
    g.labScore = GradeJson.str(raw, 'labScore');
    g.finalScore = GradeJson.str(raw, 'finalScore');
    g.gradePoint = GradeJson.str(raw, 'gradePoint');
    g.makeupScore = GradeJson.str(raw, 'makeupScore');
    g.retakeStatus = GradeJson.str(raw, 'retakeStatus');
    g.teacher = GradeJson.str(raw, 'teacher');
    g.scoreSystem = GradeJson.str(raw, 'scoreSystem');
    g.note = GradeJson.str(raw, 'note');
    return g;
  }
}

export class GradeReport {
  enrollmentSummary: EnrollmentSummary | null = null;
  termSummaries: TermSummary[] = [];
  majorGrades: CourseGrade[] = [];
  minorGrades: CourseGrade[] = [];
  statisticsAt: string = '';

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    if (this.enrollmentSummary !== null) {
      o['enrollmentSummary'] = this.enrollmentSummary.toJson();
    }
    const ts: Record<string, Object>[] = [];
    for (const t of this.termSummaries) {
      ts.push(t.toJson());
    }
    o['termSummaries'] = ts;
    const majors: Record<string, Object>[] = [];
    for (const g of this.majorGrades) {
      majors.push(g.toJson());
    }
    o['majorGrades'] = majors;
    const minors: Record<string, Object>[] = [];
    for (const g of this.minorGrades) {
      minors.push(g.toJson());
    }
    o['minorGrades'] = minors;
    o['statisticsAt'] = this.statisticsAt;
    return o;
  }

  static fromJson(raw: Record<string, Object>): GradeReport {
    const r = new GradeReport();
    const es = raw['enrollmentSummary'];
    if (es !== null && es !== undefined && typeof es === 'object' && !Array.isArray(es)) {
      r.enrollmentSummary = EnrollmentSummary.fromJson(es as Record<string, Object>);
    }
    const ts = raw['termSummaries'];
    if (Array.isArray(ts)) {
      for (const item of ts as Object[]) {
        if (item !== null && typeof item === 'object') {
          r.termSummaries.push(TermSummary.fromJson(item as Record<string, Object>));
        }
      }
    }
    const majors = raw['majorGrades'];
    if (Array.isArray(majors)) {
      for (const item of majors as Object[]) {
        if (item !== null && typeof item === 'object') {
          r.majorGrades.push(CourseGrade.fromJson(item as Record<string, Object>));
        }
      }
    }
    const minors = raw['minorGrades'];
    if (Array.isArray(minors)) {
      for (const item of minors as Object[]) {
        if (item !== null && typeof item === 'object') {
          r.minorGrades.push(CourseGrade.fromJson(item as Record<string, Object>));
        }
      }
    }
    r.statisticsAt = GradeJson.str(raw, 'statisticsAt');
    return r;
  }

  /** 复刻原版 AcademicWeightedGpaCalculator：按主修学分加权，排除三类通识选修课。 */
  weightedGpaForTerm(term: string): string {
    const excluded: string[] = ['科学探索与技术创新', '社会科学与公共责任', '经典阅读与写作沟通'];
    let weightedPoints = 0;
    let totalCredits = 0;
    for (const g of this.majorGrades) {
      if (g.term !== term) {
        continue;
      }
      const cat = g.category.trim();
      let skip = false;
      for (const ex of excluded) {
        if (cat.startsWith(ex)) {
          skip = true;
          break;
        }
      }
      if (skip) {
        continue;
      }
      const credit = Number(g.credit.trim());
      const point = Number(g.gradePoint.trim());
      if (g.credit.trim().length === 0 || g.gradePoint.trim().length === 0 ||
        isNaN(credit) || isNaN(point) || credit <= 0) {
        return '';
      }
      weightedPoints += point * credit;
      totalCredits += credit;
    }
    if (totalCredits <= 0) {
      return '';
    }
    const roundedHundredths = Math.round(weightedPoints / totalCredits * 100 + 1e-9);
    return (roundedHundredths / 100).toFixed(2);
  }

  termSummaryFor(term: string): TermSummary | null {
    for (const s of this.termSummaries) {
      if (s.label() === term) {
        return s;
      }
    }
    return null;
  }
}

export class GradeJson {
  static str(raw: Record<string, Object>, key: string): string {
    const v = raw[key];
    if (v === undefined || v === null) {
      return '';
    }
    if (typeof v === 'string') {
      return v as string;
    }
    if (typeof v === 'number' || typeof v === 'boolean') {
      return `${v as Object}`;
    }
    return '';
  }
}