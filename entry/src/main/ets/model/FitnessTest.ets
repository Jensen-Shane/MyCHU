/**
 * 体测计算器领域模型与评分规则。
 * 对齐原版 lib/apps/fitness_test/fitness_test_models.dart 与 fitness_test_standard.dart，
 * 依据《国家学生体质健康标准（2014 年修订）》大学阶段评分表。
 * 仅本地计算，不上传、不持久化身高体重与成绩。
 */

export enum FitnessTestGender {
  MALE = 'male',
  FEMALE = 'female'
}

export enum FitnessTestGradeGroup {
  LOWER = 'lower',
  UPPER = 'upper'
}

export enum FitnessTestGradeYear {
  FRESHMAN = 1,
  SOPHOMORE = 2,
  JUNIOR = 3,
  SENIOR = 4
}

export enum FitnessTestGrade {
  EXCELLENT = '优秀',
  GOOD = '良好',
  PASS = '及格',
  FAIL = '不及格'
}

export enum FitnessTestBmiBand {
  LOW_WEIGHT = '低体重',
  NORMAL = '正常',
  OVERWEIGHT = '超重',
  OBESE = '肥胖'
}

export enum FitnessTestItem {
  BMI = 'bmi',
  VITAL_CAPACITY = 'vitalCapacity',
  SPRINT_50M = 'sprint50m',
  SIT_AND_REACH = 'sitAndReach',
  STANDING_JUMP = 'standingJump',
  UPPER_STRENGTH = 'upperStrength',
  ENDURANCE_RUN = 'enduranceRun'
}

export const FITNESS_TEST_ITEMS: FitnessTestItem[] = [
  FitnessTestItem.BMI,
  FitnessTestItem.VITAL_CAPACITY,
  FitnessTestItem.SPRINT_50M,
  FitnessTestItem.SIT_AND_REACH,
  FitnessTestItem.STANDING_JUMP,
  FitnessTestItem.UPPER_STRENGTH,
  FitnessTestItem.ENDURANCE_RUN
];

export const FITNESS_TEST_GENDERS: FitnessTestGender[] = [
  FitnessTestGender.MALE,
  FitnessTestGender.FEMALE
];

export const FITNESS_TEST_GRADE_YEARS: FitnessTestGradeYear[] = [
  FitnessTestGradeYear.FRESHMAN,
  FitnessTestGradeYear.SOPHOMORE,
  FitnessTestGradeYear.JUNIOR,
  FitnessTestGradeYear.SENIOR
];

export function fitnessGenderLabel(gender: FitnessTestGender): string {
  return gender === FitnessTestGender.MALE ? '男' : '女';
}

export function fitnessGradeGroupLabel(group: FitnessTestGradeGroup): string {
  return group === FitnessTestGradeGroup.LOWER ? '大一·大二' : '大三·大四';
}

export function fitnessGradeYearLabel(year: FitnessTestGradeYear): string {
  switch (year) {
    case FitnessTestGradeYear.FRESHMAN:
      return '大一';
    case FitnessTestGradeYear.SOPHOMORE:
      return '大二';
    case FitnessTestGradeYear.JUNIOR:
      return '大三';
    default:
      return '大四';
  }
}

export function fitnessGradeYearForNumber(year: number): FitnessTestGradeYear | null {
  switch (year) {
    case 1:
      return FitnessTestGradeYear.FRESHMAN;
    case 2:
      return FitnessTestGradeYear.SOPHOMORE;
    case 3:
      return FitnessTestGradeYear.JUNIOR;
    case 4:
      return FitnessTestGradeYear.SENIOR;
    default:
      return null;
  }
}

export function fitnessGradeGroupForYear(year: FitnessTestGradeYear): FitnessTestGradeGroup {
  return year <= FitnessTestGradeYear.SOPHOMORE
    ? FitnessTestGradeGroup.LOWER
    : FitnessTestGradeGroup.UPPER;
}

export function fitnessItemWeightPercent(item: FitnessTestItem): number {
  switch (item) {
    case FitnessTestItem.BMI:
      return 15;
    case FitnessTestItem.VITAL_CAPACITY:
      return 15;
    case FitnessTestItem.SPRINT_50M:
      return 20;
    case FitnessTestItem.SIT_AND_REACH:
      return 10;
    case FitnessTestItem.STANDING_JUMP:
      return 10;
    case FitnessTestItem.UPPER_STRENGTH:
      return 10;
    default:
      return 20;
  }
}

export function fitnessItemLabel(item: FitnessTestItem, gender: FitnessTestGender): string {
  switch (item) {
    case FitnessTestItem.BMI:
      return '体重指数';
    case FitnessTestItem.VITAL_CAPACITY:
      return '肺活量';
    case FitnessTestItem.SPRINT_50M:
      return '50 米跑';
    case FitnessTestItem.SIT_AND_REACH:
      return '坐位体前屈';
    case FitnessTestItem.STANDING_JUMP:
      return '立定跳远';
    case FitnessTestItem.UPPER_STRENGTH:
      return gender === FitnessTestGender.MALE ? '引体向上' : '一分钟仰卧起坐';
    default:
      return gender === FitnessTestGender.MALE ? '1000 米跑' : '800 米跑';
  }
}

export function fitnessItemUnit(item: FitnessTestItem): string {
  switch (item) {
    case FitnessTestItem.BMI:
      return '';
    case FitnessTestItem.VITAL_CAPACITY:
      return 'ml';
    case FitnessTestItem.SPRINT_50M:
      return '秒';
    case FitnessTestItem.SIT_AND_REACH:
      return '厘米';
    case FitnessTestItem.STANDING_JUMP:
      return '厘米';
    case FitnessTestItem.UPPER_STRENGTH:
      return '次';
    default:
      return '分 秒';
  }
}

export function fitnessItemIsBonus(item: FitnessTestItem): boolean {
  return item === FitnessTestItem.UPPER_STRENGTH || item === FitnessTestItem.ENDURANCE_RUN;
}

export function fitnessItemIsLowerBetter(item: FitnessTestItem): boolean {
  return item === FitnessTestItem.SPRINT_50M || item === FitnessTestItem.ENDURANCE_RUN;
}

export function fitnessGradeForScore(score: number): FitnessTestGrade {
  if (score >= 90) {
    return FitnessTestGrade.EXCELLENT;
  }
  if (score >= 80) {
    return FitnessTestGrade.GOOD;
  }
  if (score >= 60) {
    return FitnessTestGrade.PASS;
  }
  return FitnessTestGrade.FAIL;
}

export function fitnessGradeMinimumScore(grade: FitnessTestGrade): number {
  switch (grade) {
    case FitnessTestGrade.EXCELLENT:
      return 90;
    case FitnessTestGrade.GOOD:
      return 80;
    case FitnessTestGrade.PASS:
      return 60;
    default:
      return 0;
  }
}

export function fitnessNextGrade(grade: FitnessTestGrade): FitnessTestGrade | null {
  switch (grade) {
    case FitnessTestGrade.FAIL:
      return FitnessTestGrade.PASS;
    case FitnessTestGrade.PASS:
      return FitnessTestGrade.GOOD;
    case FitnessTestGrade.GOOD:
      return FitnessTestGrade.EXCELLENT;
    default:
      return null;
  }
}

export function formatFitnessScore(value: number): string {
  return value.toFixed(1);
}

/**
 * 按学号与当前学年推算年级，只在能确定为在读本科生年级时返回。
 * 学号前四位是入学年份，学年从 9 月开始；结果只作为可改选的初始值。
 */
export function fitnessGradeYearForStudentNumber(studentNumber: string, identity: string, now: Date): FitnessTestGradeYear | null {
  // 门户资料可能不返回身份；只有明确拿到非本科身份时才排除，避免研究生误推。
  if (identity.trim().length > 0 && identity.indexOf('本科') < 0) {
    return null;
  }
  const match = /^(\d{4})/.exec(studentNumber.trim());
  if (match === null) {
    return null;
  }
  const enrollmentYear = parseInt(match[1], 10);
  if (isNaN(enrollmentYear) || enrollmentYear < 2000) {
    return null;
  }
  const month = now.getMonth() + 1;
  const academicStartYear = month >= 9 ? now.getFullYear() : now.getFullYear() - 1;
  return fitnessGradeYearForNumber(academicStartYear - enrollmentYear + 1);
}

class ScoreRow {
  score: number;
  lowerGrade: number;
  upperGrade: number;

  constructor(score: number, lowerGrade: number, upperGrade: number) {
    this.score = score;
    this.lowerGrade = lowerGrade;
    this.upperGrade = upperGrade;
  }
}

export class FitnessTestInput {
  gender: FitnessTestGender | null = null;
  gradeGroup: FitnessTestGradeGroup | null = null;
  heightCm: number | null = null;
  weightKg: number | null = null;
  vitalCapacityMl: number | null = null;
  sprint50mSeconds: number | null = null;
  sitAndReachCm: number | null = null;
  standingJumpCm: number | null = null;
  upperStrengthCount: number | null = null;
  enduranceRunSeconds: number | null = null;

  hasProfile(): boolean {
    return this.gender !== null && this.gradeGroup !== null;
  }
}

export class FitnessTestItemResult {
  item: FitnessTestItem;
  value: number | null;
  score: number | null;
  bonus: number;
  bmiBand: FitnessTestBmiBand | null;

  constructor(item: FitnessTestItem, value: number | null = null, score: number | null = null,
    bonus: number = 0, bmiBand: FitnessTestBmiBand | null = null) {
    this.item = item;
    this.value = value;
    this.score = score;
    this.bonus = bonus;
    this.bmiBand = bmiBand;
  }

  isScored(): boolean {
    return this.score !== null;
  }

  weightedScore(): number | null {
    if (this.score === null) {
      return null;
    }
    return this.score * fitnessItemWeightPercent(this.item) / 100;
  }
}

export class FitnessTestResult {
  items: FitnessTestItemResult[] = [];
  standardScore: number | null = null;
  bonusScore: number = 0;
  totalScore: number | null = null;
  grade: FitnessTestGrade | null = null;
  bmi: number | null = null;
  bmiBand: FitnessTestBmiBand | null = null;

  isComplete(): boolean {
    return this.totalScore !== null;
  }

  scoredItemCount(): number {
    let count = 0;
    for (const item of this.items) {
      if (item.score !== null) {
        count += 1;
      }
    }
    return count;
  }

  resultFor(item: FitnessTestItem): FitnessTestItemResult | null {
    for (const result of this.items) {
      if (result.item === item) {
        return result;
      }
    }
    return null;
  }

  nextGrade(): FitnessTestGrade | null {
    return this.grade === null ? null : fitnessNextGrade(this.grade);
  }

  pointsToNextGrade(): number | null {
    const next = this.nextGrade();
    const total = this.totalScore;
    if (next === null || total === null) {
      return null;
    }
    return Math.round((fitnessGradeMinimumScore(next) - total) * 10) / 10;
  }
}

export class FitnessHeadroomItem {
  item: FitnessTestItem;
  gain: number;

  constructor(item: FitnessTestItem, gain: number) {
    this.item = item;
    this.gain = gain;
  }
}

export function fitnessHeadroom(result: FitnessTestResult): FitnessHeadroomItem[] {
  const list: FitnessHeadroomItem[] = [];
  for (const item of result.items) {
    if (item.score !== null) {
      const gain = (100 - item.score) * fitnessItemWeightPercent(item.item) / 100;
      if (gain > 0) {
        list.push(new FitnessHeadroomItem(item.item, gain));
      }
    }
  }
  list.sort((a: FitnessHeadroomItem, b: FitnessHeadroomItem) => b.gain - a.gain);
  return list;
}

export class FitnessTestStandard {
  static readonly maximumStandardScore: number = 100;
  static readonly maximumBonusScore: number = 20;
  static readonly maximumTotalScore: number = 120;
  static readonly maximumItemBonus: number = 10;

  static readonly run1000BonusSteps: number[] = [4, 8, 12, 16, 20, 23, 26, 29, 32, 35];
  static readonly sitUpBonusSteps: number[] = [2, 4, 6, 7, 8, 9, 10, 11, 12, 13];
  static readonly run800BonusSteps: number[] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50];

  static roundToTenth(value: number): number {
    return Math.round(value * 10) / 10;
  }

  static bmiFor(heightCm: number, weightKg: number): number {
    const meters = heightCm / 100;
    return FitnessTestStandard.roundToTenth(weightKg / (meters * meters));
  }

  static bmiBandFor(bmi: number, gender: FitnessTestGender): FitnessTestBmiBand {
    const lowWeightCeiling = gender === FitnessTestGender.MALE ? 17.8 : 17.1;
    if (bmi <= lowWeightCeiling) {
      return FitnessTestBmiBand.LOW_WEIGHT;
    }
    if (bmi <= 23.9) {
      return FitnessTestBmiBand.NORMAL;
    }
    if (bmi <= 27.9) {
      return FitnessTestBmiBand.OVERWEIGHT;
    }
    return FitnessTestBmiBand.OBESE;
  }

  static bmiScoreFor(band: FitnessTestBmiBand): number {
    switch (band) {
      case FitnessTestBmiBand.NORMAL:
        return 100;
      case FitnessTestBmiBand.LOW_WEIGHT:
      case FitnessTestBmiBand.OVERWEIGHT:
        return 80;
      default:
        return 60;
    }
  }

  static evaluate(input: FitnessTestInput): FitnessTestResult {
    const gender = input.gender;
    const gradeGroup = input.gradeGroup;
    const heightCm = input.heightCm;
    const weightKg = input.weightKg;
    const hasBodyMetrics = heightCm !== null && weightKg !== null && heightCm > 0 && weightKg > 0;
    const bmi = hasBodyMetrics ? FitnessTestStandard.bmiFor(heightCm as number, weightKg as number) : null;
    const band = bmi === null || gender === null ? null : FitnessTestStandard.bmiBandFor(bmi, gender);

    const items: FitnessTestItemResult[] = [
      new FitnessTestItemResult(
        FitnessTestItem.BMI,
        bmi,
        band === null ? null : FitnessTestStandard.bmiScoreFor(band),
        0,
        band
      ),
      FitnessTestStandard.scoreItem(FitnessTestItem.VITAL_CAPACITY, input.vitalCapacityMl, gender, gradeGroup),
      FitnessTestStandard.scoreItem(FitnessTestItem.SPRINT_50M, input.sprint50mSeconds, gender, gradeGroup),
      FitnessTestStandard.scoreItem(FitnessTestItem.SIT_AND_REACH, input.sitAndReachCm, gender, gradeGroup),
      FitnessTestStandard.scoreItem(FitnessTestItem.STANDING_JUMP, input.standingJumpCm, gender, gradeGroup),
      FitnessTestStandard.scoreItem(FitnessTestItem.UPPER_STRENGTH, input.upperStrengthCount, gender, gradeGroup),
      FitnessTestStandard.scoreItem(FitnessTestItem.ENDURANCE_RUN, input.enduranceRunSeconds, gender, gradeGroup)
    ];

    let rawStandardScore = 0;
    let bonusScore = 0;
    let scoredCount = 0;
    for (const item of items) {
      const weighted = item.weightedScore();
      if (weighted !== null) {
        scoredCount += 1;
        rawStandardScore += weighted;
      }
      bonusScore += item.bonus;
    }

    const isComplete = scoredCount === items.length;
    let standardScore: number | null = null;
    let totalScore: number | null = null;
    let grade: FitnessTestGrade | null = null;
    let finalBonus = 0;
    if (isComplete) {
      let rounded = FitnessTestStandard.roundToTenth(rawStandardScore);
      if (rounded < 0) {
        rounded = 0;
      }
      if (rounded > FitnessTestStandard.maximumStandardScore) {
        rounded = FitnessTestStandard.maximumStandardScore;
      }
      standardScore = rounded;
      if (bonusScore < 0) {
        finalBonus = 0;
      } else if (bonusScore > FitnessTestStandard.maximumBonusScore) {
        finalBonus = FitnessTestStandard.maximumBonusScore;
      } else {
        finalBonus = bonusScore;
      }
      totalScore = FitnessTestStandard.roundToTenth(standardScore + finalBonus);
      grade = fitnessGradeForScore(totalScore);
    }

    const result = new FitnessTestResult();
    result.items = items;
    result.standardScore = standardScore;
    result.bonusScore = finalBonus;
    result.totalScore = totalScore;
    result.grade = grade;
    result.bmi = bmi;
    result.bmiBand = band;
    return result;
  }

  private static scoreItem(item: FitnessTestItem, value: number | null,
    gender: FitnessTestGender | null, gradeGroup: FitnessTestGradeGroup | null): FitnessTestItemResult {
    if (value === null) {
      return new FitnessTestItemResult(item);
    }
    if (gender === null || gradeGroup === null) {
      return new FitnessTestItemResult(item, value);
    }
    const score = FitnessTestStandard.scoreFor(item, value, gender, gradeGroup);
    const bonus = FitnessTestStandard.bonusFor(item, value, gender, gradeGroup);
    return new FitnessTestItemResult(item, value, score, bonus);
  }

  static scoreFor(item: FitnessTestItem, value: number, gender: FitnessTestGender,
    gradeGroup: FitnessTestGradeGroup): number {
    let rows: ScoreRow[] = [];
    switch (item) {
      case FitnessTestItem.VITAL_CAPACITY:
        rows = gender === FitnessTestGender.MALE ? MALE_VITAL_CAPACITY : FEMALE_VITAL_CAPACITY;
        break;
      case FitnessTestItem.SPRINT_50M:
        rows = gender === FitnessTestGender.MALE ? MALE_SPRINT_50M : FEMALE_SPRINT_50M;
        break;
      case FitnessTestItem.SIT_AND_REACH:
        rows = gender === FitnessTestGender.MALE ? MALE_SIT_AND_REACH : FEMALE_SIT_AND_REACH;
        break;
      case FitnessTestItem.STANDING_JUMP:
        rows = gender === FitnessTestGender.MALE ? MALE_STANDING_JUMP : FEMALE_STANDING_JUMP;
        break;
      case FitnessTestItem.UPPER_STRENGTH:
        rows = gender === FitnessTestGender.MALE ? MALE_UPPER_STRENGTH : FEMALE_UPPER_STRENGTH;
        break;
      case FitnessTestItem.ENDURANCE_RUN:
        rows = gender === FitnessTestGender.MALE ? MALE_ENDURANCE_RUN : FEMALE_ENDURANCE_RUN;
        break;
      default:
        rows = [];
        break;
    }
    const lowerBetter = fitnessItemIsLowerBetter(item);
    for (const row of rows) {
      const threshold = gradeGroup === FitnessTestGradeGroup.LOWER ? row.lowerGrade : row.upperGrade;
      const reached = lowerBetter ? value <= threshold : value >= threshold;
      if (reached) {
        return row.score;
      }
    }
    return 0;
  }

  static bonusFor(item: FitnessTestItem, value: number, gender: FitnessTestGender,
    gradeGroup: FitnessTestGradeGroup): number {
    if (!fitnessItemIsBonus(item)) {
      return 0;
    }
    const achieved = Math.round(value);
    const isMale = gender === FitnessTestGender.MALE;
    if (item === FitnessTestItem.UPPER_STRENGTH) {
      if (isMale) {
        const extra = achieved - FitnessTestStandard.pullUpStandardCount(gradeGroup);
        if (extra <= 0) {
          return 0;
        }
        return extra > FitnessTestStandard.maximumItemBonus ? FitnessTestStandard.maximumItemBonus : extra;
      }
      const extra = achieved - FitnessTestStandard.sitUpStandardCount(gradeGroup);
      return FitnessTestStandard.stepBonus(extra, FitnessTestStandard.sitUpBonusSteps);
    }
    const standardSeconds = isMale
      ? FitnessTestStandard.run1000StandardSeconds(gradeGroup)
      : FitnessTestStandard.run800StandardSeconds(gradeGroup);
    const savedSeconds = standardSeconds - achieved;
    return FitnessTestStandard.stepBonus(savedSeconds, isMale ? FitnessTestStandard.run1000BonusSteps : FitnessTestStandard.run800BonusSteps);
  }

  private static stepBonus(extra: number, steps: number[]): number {
    if (extra <= 0) {
      return 0;
    }
    let bonus = 0;
    for (let index = 0; index < steps.length; index++) {
      if (extra < steps[index]) {
        break;
      }
      bonus = index + 1;
    }
    return bonus;
  }

  private static pullUpStandardCount(gradeGroup: FitnessTestGradeGroup): number {
    return gradeGroup === FitnessTestGradeGroup.LOWER ? 19 : 20;
  }

  private static sitUpStandardCount(gradeGroup: FitnessTestGradeGroup): number {
    return gradeGroup === FitnessTestGradeGroup.LOWER ? 56 : 57;
  }

  private static run1000StandardSeconds(gradeGroup: FitnessTestGradeGroup): number {
    return gradeGroup === FitnessTestGradeGroup.LOWER ? 197 : 195;
  }

  private static run800StandardSeconds(gradeGroup: FitnessTestGradeGroup): number {
    return gradeGroup === FitnessTestGradeGroup.LOWER ? 198 : 196;
  }
}

const MALE_VITAL_CAPACITY: ScoreRow[] = [
  new ScoreRow(100, 5040, 5140), new ScoreRow(95, 4920, 5020), new ScoreRow(90, 4800, 4900),
  new ScoreRow(85, 4550, 4650), new ScoreRow(80, 4300, 4400), new ScoreRow(78, 4180, 4280),
  new ScoreRow(76, 4060, 4160), new ScoreRow(74, 3940, 4040), new ScoreRow(72, 3820, 3920),
  new ScoreRow(70, 3700, 3800), new ScoreRow(68, 3580, 3680), new ScoreRow(66, 3460, 3560),
  new ScoreRow(64, 3340, 3440), new ScoreRow(62, 3220, 3320), new ScoreRow(60, 3100, 3200),
  new ScoreRow(50, 2940, 3030), new ScoreRow(40, 2780, 2860), new ScoreRow(30, 2620, 2690),
  new ScoreRow(20, 2460, 2520), new ScoreRow(10, 2300, 2350)
];

const FEMALE_VITAL_CAPACITY: ScoreRow[] = [
  new ScoreRow(100, 3400, 3450), new ScoreRow(95, 3350, 3400), new ScoreRow(90, 3300, 3350),
  new ScoreRow(85, 3150, 3200), new ScoreRow(80, 3000, 3050), new ScoreRow(78, 2900, 2950),
  new ScoreRow(76, 2800, 2850), new ScoreRow(74, 2700, 2750), new ScoreRow(72, 2600, 2650),
  new ScoreRow(70, 2500, 2550), new ScoreRow(68, 2400, 2450), new ScoreRow(66, 2300, 2350),
  new ScoreRow(64, 2200, 2250), new ScoreRow(62, 2100, 2150), new ScoreRow(60, 2000, 2050),
  new ScoreRow(50, 1960, 2010), new ScoreRow(40, 1920, 1970), new ScoreRow(30, 1880, 1930),
  new ScoreRow(20, 1840, 1890), new ScoreRow(10, 1800, 1850)
];

const MALE_SPRINT_50M: ScoreRow[] = [
  new ScoreRow(100, 6.7, 6.6), new ScoreRow(95, 6.8, 6.7), new ScoreRow(90, 6.9, 6.8),
  new ScoreRow(85, 7, 6.9), new ScoreRow(80, 7.1, 7), new ScoreRow(78, 7.3, 7.2),
  new ScoreRow(76, 7.5, 7.4), new ScoreRow(74, 7.7, 7.6), new ScoreRow(72, 7.9, 7.8),
  new ScoreRow(70, 8.1, 8), new ScoreRow(68, 8.3, 8.2), new ScoreRow(66, 8.5, 8.4),
  new ScoreRow(64, 8.7, 8.6), new ScoreRow(62, 8.9, 8.8), new ScoreRow(60, 9.1, 9),
  new ScoreRow(50, 9.3, 9.2), new ScoreRow(40, 9.5, 9.4), new ScoreRow(30, 9.7, 9.6),
  new ScoreRow(20, 9.9, 9.8), new ScoreRow(10, 10.1, 10)
];

const FEMALE_SPRINT_50M: ScoreRow[] = [
  new ScoreRow(100, 7.5, 7.4), new ScoreRow(95, 7.6, 7.5), new ScoreRow(90, 7.7, 7.6),
  new ScoreRow(85, 8, 7.9), new ScoreRow(80, 8.3, 8.2), new ScoreRow(78, 8.5, 8.4),
  new ScoreRow(76, 8.7, 8.6), new ScoreRow(74, 8.9, 8.8), new ScoreRow(72, 9.1, 9),
  new ScoreRow(70, 9.3, 9.2), new ScoreRow(68, 9.5, 9.4), new ScoreRow(66, 9.7, 9.6),
  new ScoreRow(64, 9.9, 9.8), new ScoreRow(62, 10.1, 10), new ScoreRow(60, 10.3, 10.2),
  new ScoreRow(50, 10.5, 10.4), new ScoreRow(40, 10.7, 10.6), new ScoreRow(30, 10.9, 10.8),
  new ScoreRow(20, 11.1, 11), new ScoreRow(10, 11.3, 11.2)
];

const MALE_SIT_AND_REACH: ScoreRow[] = [
  new ScoreRow(100, 24.9, 25.1), new ScoreRow(95, 23.1, 23.3), new ScoreRow(90, 21.3, 21.5),
  new ScoreRow(85, 19.5, 19.9), new ScoreRow(80, 17.7, 18.2), new ScoreRow(78, 16.3, 16.8),
  new ScoreRow(76, 14.9, 15.4), new ScoreRow(74, 13.5, 14), new ScoreRow(72, 12.1, 12.6),
  new ScoreRow(70, 10.7, 11.2), new ScoreRow(68, 9.3, 9.8), new ScoreRow(66, 7.9, 8.4),
  new ScoreRow(64, 6.5, 7), new ScoreRow(62, 5.1, 5.6), new ScoreRow(60, 3.7, 4.2),
  new ScoreRow(50, 2.7, 3.2), new ScoreRow(40, 1.7, 2.2), new ScoreRow(30, 0.7, 1.2),
  new ScoreRow(20, -0.3, 0.2), new ScoreRow(10, -1.3, -0.8)
];

const FEMALE_SIT_AND_REACH: ScoreRow[] = [
  new ScoreRow(100, 25.8, 26.3), new ScoreRow(95, 24, 24.4), new ScoreRow(90, 22.2, 22.4),
  new ScoreRow(85, 20.6, 21), new ScoreRow(80, 19, 19.5), new ScoreRow(78, 17.7, 18.2),
  new ScoreRow(76, 16.4, 16.9), new ScoreRow(74, 15.1, 15.6), new ScoreRow(72, 13.8, 14.3),
  new ScoreRow(70, 12.5, 13), new ScoreRow(68, 11.2, 11.7), new ScoreRow(66, 9.9, 10.4),
  new ScoreRow(64, 8.6, 9.1), new ScoreRow(62, 7.3, 7.8), new ScoreRow(60, 6, 6.5),
  new ScoreRow(50, 5.2, 5.7), new ScoreRow(40, 4.4, 4.9), new ScoreRow(30, 3.6, 4.1),
  new ScoreRow(20, 2.8, 3.3), new ScoreRow(10, 2, 2.5)
];

const MALE_STANDING_JUMP: ScoreRow[] = [
  new ScoreRow(100, 273, 275), new ScoreRow(95, 268, 270), new ScoreRow(90, 263, 265),
  new ScoreRow(85, 256, 258), new ScoreRow(80, 248, 250), new ScoreRow(78, 244, 246),
  new ScoreRow(76, 240, 242), new ScoreRow(74, 236, 238), new ScoreRow(72, 232, 234),
  new ScoreRow(70, 228, 230), new ScoreRow(68, 224, 226), new ScoreRow(66, 220, 222),
  new ScoreRow(64, 216, 218), new ScoreRow(62, 212, 214), new ScoreRow(60, 208, 210),
  new ScoreRow(50, 203, 205), new ScoreRow(40, 198, 200), new ScoreRow(30, 193, 195),
  new ScoreRow(20, 188, 190), new ScoreRow(10, 183, 185)
];

const FEMALE_STANDING_JUMP: ScoreRow[] = [
  new ScoreRow(100, 207, 208), new ScoreRow(95, 201, 202), new ScoreRow(90, 195, 196),
  new ScoreRow(85, 188, 189), new ScoreRow(80, 181, 182), new ScoreRow(78, 178, 179),
  new ScoreRow(76, 175, 176), new ScoreRow(74, 172, 173), new ScoreRow(72, 169, 170),
  new ScoreRow(70, 166, 167), new ScoreRow(68, 163, 164), new ScoreRow(66, 160, 161),
  new ScoreRow(64, 157, 158), new ScoreRow(62, 154, 155), new ScoreRow(60, 151, 152),
  new ScoreRow(50, 146, 147), new ScoreRow(40, 141, 142), new ScoreRow(30, 136, 137),
  new ScoreRow(20, 131, 132), new ScoreRow(10, 126, 127)
];

const MALE_UPPER_STRENGTH: ScoreRow[] = [
  new ScoreRow(100, 19, 20), new ScoreRow(95, 18, 19), new ScoreRow(90, 17, 18),
  new ScoreRow(85, 16, 17), new ScoreRow(80, 15, 16), new ScoreRow(76, 14, 15),
  new ScoreRow(72, 13, 14), new ScoreRow(68, 12, 13), new ScoreRow(64, 11, 12),
  new ScoreRow(60, 10, 11), new ScoreRow(50, 9, 10), new ScoreRow(40, 8, 9),
  new ScoreRow(30, 7, 8), new ScoreRow(20, 6, 7), new ScoreRow(10, 5, 6)
];

const FEMALE_UPPER_STRENGTH: ScoreRow[] = [
  new ScoreRow(100, 56, 57), new ScoreRow(95, 54, 55), new ScoreRow(90, 52, 53),
  new ScoreRow(85, 49, 50), new ScoreRow(80, 46, 47), new ScoreRow(78, 44, 45),
  new ScoreRow(76, 42, 43), new ScoreRow(74, 40, 41), new ScoreRow(72, 38, 39),
  new ScoreRow(70, 36, 37), new ScoreRow(68, 34, 35), new ScoreRow(66, 32, 33),
  new ScoreRow(64, 30, 31), new ScoreRow(62, 28, 29), new ScoreRow(60, 26, 27),
  new ScoreRow(50, 24, 25), new ScoreRow(40, 22, 23), new ScoreRow(30, 20, 21),
  new ScoreRow(20, 18, 19), new ScoreRow(10, 16, 17)
];

const MALE_ENDURANCE_RUN: ScoreRow[] = [
  new ScoreRow(100, 197, 195), new ScoreRow(95, 202, 200), new ScoreRow(90, 207, 205),
  new ScoreRow(85, 214, 212), new ScoreRow(80, 222, 220), new ScoreRow(78, 227, 225),
  new ScoreRow(76, 232, 230), new ScoreRow(74, 237, 235), new ScoreRow(72, 242, 240),
  new ScoreRow(70, 247, 245), new ScoreRow(68, 252, 250), new ScoreRow(66, 257, 255),
  new ScoreRow(64, 262, 260), new ScoreRow(62, 267, 265), new ScoreRow(60, 272, 270),
  new ScoreRow(50, 292, 290), new ScoreRow(40, 312, 310), new ScoreRow(30, 332, 330),
  new ScoreRow(20, 352, 350), new ScoreRow(10, 372, 370)
];

const FEMALE_ENDURANCE_RUN: ScoreRow[] = [
  new ScoreRow(100, 198, 196), new ScoreRow(95, 204, 202), new ScoreRow(90, 210, 208),
  new ScoreRow(85, 217, 215), new ScoreRow(80, 224, 222), new ScoreRow(78, 229, 227),
  new ScoreRow(76, 234, 232), new ScoreRow(74, 239, 237), new ScoreRow(72, 244, 242),
  new ScoreRow(70, 249, 247), new ScoreRow(68, 254, 252), new ScoreRow(66, 259, 257),
  new ScoreRow(64, 264, 262), new ScoreRow(62, 269, 267), new ScoreRow(60, 274, 272),
  new ScoreRow(50, 284, 282), new ScoreRow(40, 294, 292), new ScoreRow(30, 304, 302),
  new ScoreRow(20, 314, 312), new ScoreRow(10, 324, 322)
];