import { CourseGrade, EnrollmentSummary, GradeReport, TermSummary } from '../model/Grade';

/**
 * 成绩页表格解析：与 mod 原版 academic_affairs_html_parser.dart 的 parseGrades /
 * _parseGradeTable 保持相同判定与字段映射，只是 HTML 表格已由页面内 JS 提取为二维字符串。
 */
export class GradeParser {
  static parseTables(tables: string[][][]): GradeReport {
    const report = new GradeReport();
    let summaryTable: string[][] | null = null;
    for (const table of tables) {
      if (GradeParser.findHeaderRow(table, ['学年度', '平均绩点']).length > 0) {
        summaryTable = table;
        break;
      }
    }
    if (summaryTable === null) {
      throw new Error('未找到成绩汇总表');
    }
    for (const cells of summaryTable) {
      if (cells.length >= 5 && /^\d{4}-\d{4}$/.test(cells[0])) {
        const t = new TermSummary();
        t.academicYear = cells[0];
        t.semester = cells[1];
        t.courseCount = cells[2];
        t.totalCredits = cells[3];
        t.averageGpa = cells[4];
        report.termSummaries.push(t);
      } else if (cells.length >= 4 && cells[0] === '在校汇总') {
        const e = new EnrollmentSummary();
        e.courseCount = cells[1];
        e.totalCredits = cells[2];
        e.averageGpa = cells[3];
        report.enrollmentSummary = e;
      } else if (cells.length > 0 && cells[0].startsWith('统计时间')) {
        report.statisticsAt = GradeParser.stripStatisticsPrefix(cells[0]);
      }
    }

    const gradeTables: string[][][] = [];
    for (const table of tables) {
      if (GradeParser.findHeaderRow(table, ['课程代码', '课程名称']).length > 0) {
        gradeTables.push(table);
      }
    }
    if (gradeTables.length === 0) {
      throw new Error('未找到课程成绩表');
    }
    report.majorGrades = GradeParser.parseGradeTable(gradeTables[0], 'major');
    if (gradeTables.length > 1) {
      report.minorGrades = GradeParser.parseGradeTable(gradeTables[1], 'minor');
    }
    return report;
  }

  private static stripStatisticsPrefix(text: string): string {
    let value = text.trim();
    if (value.startsWith('统计时间:')) {
      value = value.substring('统计时间:'.length);
    } else if (value.startsWith('统计时间：')) {
      value = value.substring('统计时间：'.length);
    }
    return value.trim();
  }

  private static findHeaderRow(table: string[][], required: string[]): string[] {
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

  private static parseGradeTable(table: string[][], scope: string): CourseGrade[] {
    const headers = GradeParser.findHeaderRow(table, ['课程代码', '课程名称']);
    const grades: CourseGrade[] = [];
    for (const values of table) {
      if (values.length === 0 || values[0] === '学年学期') {
        continue;
      }
      const data: Record<string, string> = {};
      for (let i = 0; i < headers.length; i++) {
        data[headers[i]] = i < values.length ? values[i] : '';
      }
      const courseName = GradeParser.cell(data, '课程名称');
      const courseCode = GradeParser.cell(data, '课程代码');
      if (courseName.length === 0 && courseCode.length === 0) {
        continue;
      }
      const g = new CourseGrade();
      g.scope = scope;
      g.term = GradeParser.cell(data, '学年学期');
      g.courseCode = courseCode;
      g.courseSequence = GradeParser.cell(data, '课程序号');
      g.courseName = courseName;
      g.category = GradeParser.cell(data, '课程类别');
      g.credit = GradeParser.cell(data, '学分');
      g.midtermScore = GradeParser.cell(data, '期中成绩');
      g.finalExamScore = GradeParser.cell(data, '期末成绩');
      g.usualScore = GradeParser.cell(data, '平时成绩');
      g.totalScore = GradeParser.cell(data, '总评成绩');
      g.labScore = GradeParser.cell(data, '实验成绩');
      g.finalScore = GradeParser.cell(data, '最终');
      g.gradePoint = GradeParser.cell(data, '绩点');
      g.makeupScore = GradeParser.cell(data, '补考成绩');
      g.retakeStatus = GradeParser.cell(data, '是否重修');
      g.teacher = GradeParser.cell(data, '任课教师');
      g.scoreSystem = GradeParser.cell(data, '成绩记分制');
      g.note = GradeParser.cell(data, '备注');
      grades.push(g);
    }
    return grades;
  }
}