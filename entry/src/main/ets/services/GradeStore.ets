import { Prefs } from '../common/Prefs';
import { GradeReport } from '../model/Grade';

const KEY_GRADE_REPORT: string = 'grades_report_v1';
const KEY_GRADE_FETCHED_AT: string = 'grades_fetched_at_v1';

export class GradeStore {
  static load(): GradeReport | null {
    const raw = Prefs.getString(KEY_GRADE_REPORT, '');
    if (raw.length === 0) {
      return null;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, Object>;
      return GradeReport.fromJson(obj);
    } catch (e) {
      return null;
    }
  }

  static save(report: GradeReport): void {
    Prefs.putString(KEY_GRADE_REPORT, JSON.stringify(report.toJson()));
    Prefs.putString(KEY_GRADE_FETCHED_AT, new Date().toISOString());
  }

  static fetchedAt(): string {
    return Prefs.getString(KEY_GRADE_FETCHED_AT, '');
  }
}