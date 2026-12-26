import { AcademicExam } from '../model/Exam';

/** 考试安排表解析，对齐原版 academic_affairs_html_parser.dart 的 parseExams。 */
export class ExamParser {
  static hasExamTable(tables: string[][][]): boolean {
    for (const table of tables) {
      if (ExamParser.findHeaderRow(table).length > 0) {
        return true;
      }
    }
    return false;
  }

  static parseTables(tables: string[][][]): AcademicExam[] {
    let target: string[][] | null = null;
    for (const table of tables) {
      if (ExamParser.findHeaderRow(table).length > 0) {
        target = table;
        break;
      }
    }
    if (target === null) {
      throw new Error('未找到考试安排表');
    }
    const headers = ExamParser.findHeaderRow(target);
    const exams: AcademicExam[] = [];
    for (const values of target) {
      if (values.length === 0 || values[0] === '课程序号') {
        continue;
      }
      const data: Record<string, string> = {};
      for (let i = 0; i < headers.length; i++) {
        data[headers[i]] = i < values.length ? values[i] : '';
      }
      const sequence = ExamParser.cell(data, '课程序号');
      const name = ExamParser.cell(data, '课程名称');
      if (sequence.length === 0 && name.length === 0) {
        continue;
      }
      const e = new AcademicExam();
      e.courseSequence = sequence;
      e.courseName = name;
      e.examType = ExamParser.cell(data, '考试类别');
      e.examDate = ExamParser.cell(data, '考试日期');
      e.arrangement = ExamParser.cell(data, '考试安排');
      e.location = ExamParser.cell(data, '考试地点');
      e.seat = ExamParser.cell(data, '考场座位号');
      e.status = ExamParser.cell(data, '考试情况');
      e.note = ExamParser.cell(data, '其它说明');
      exams.push(e);
    }
    // 已安排在前，其余按考试日期字符串升序；日期相同保持原顺序。
    const indexed: ExamSortItem[] = [];
    for (let i = 0; i < exams.length; i++) {
      indexed.push(new ExamSortItem(exams[i], i));
    }
    indexed.sort((a: ExamSortItem, b: ExamSortItem) => {
      const sa = a.exam.isScheduled();
      const sb = b.exam.isScheduled();
      if (sa !== sb) {
        return sa ? -1 : 1;
      }
      const cmp = a.exam.examDate.localeCompare(b.exam.examDate);
      if (cmp !== 0) {
        return cmp;
      }
      return a.index - b.index;
    });
    const out: AcademicExam[] = [];
    for (const item of indexed) {
      out.push(item.exam);
    }
    return out;
  }

  private static findHeaderRow(table: string[][]): string[] {
    const required: string[] = ['课程序号', '课程名称', '考试日期', '考场座位号'];
    for (const row of table) {
      let all = true;
      for (const req of required) {
        if (row.indexOf(req) < 0) {
          all = false;
          break;
        }
      }
      if (all) {
        return row;
      }
    }
    return [];
  }

  private static cell(data: Record<string, string>, key: string): string {
    const v = data[key];
    return v === undefined ? '' : v;
  }
}

class ExamSortItem {
  exam: AcademicExam;
  index: number;

  constructor(exam: AcademicExam, index: number) {
    this.exam = exam;
    this.index = index;
  }
}