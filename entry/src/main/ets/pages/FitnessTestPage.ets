import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import {
  FITNESS_TEST_GENDERS,
  FITNESS_TEST_GRADE_YEARS,
  FitnessHeadroomItem,
  FitnessTestGender,
  FitnessTestGrade,
  FitnessTestGradeGroup,
  FitnessTestGradeYear,
  FitnessTestInput,
  FitnessTestItem,
  FitnessTestItemResult,
  FitnessTestResult,
  FitnessTestStandard,
  fitnessGenderLabel,
  fitnessGradeGroupForYear,
  fitnessGradeGroupLabel,
  fitnessGradeYearForStudentNumber,
  fitnessGradeYearLabel,
  fitnessHeadroom,
  fitnessItemLabel,
  fitnessItemWeightPercent,
  formatFitnessScore
} from '../model/FitnessTest';

function formatBound(value: number): string {
  if (value === Math.round(value)) {
    return `${Math.round(value)}`;
  }
  return `${value}`;
}

@Component
struct FitnessGradeChip {
  grade: FitnessTestGrade = FitnessTestGrade.FAIL;
  compact: boolean = false;

  build() {
    Text(this.grade)
      .fontSize(this.compact ? 12 : 14)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.grade === FitnessTestGrade.FAIL ? '#93000A' : '#00468B')
      .padding({
        left: this.compact ? 8 : 10,
        right: this.compact ? 8 : 10,
        top: this.compact ? 3 : 4,
        bottom: this.compact ? 3 : 4
      })
      .backgroundColor(this.grade === FitnessTestGrade.FAIL ? '#FFDAD6' : AppColor.brandLight)
      .borderRadius(this.compact ? 8 : 10)
  }
}

@Component
struct FitnessScoreCell {
  @Prop score: number = -1;

  private label(): string {
    return this.score < 0 ? '—' : `${this.score}`;
  }

  private color(): string {
    if (this.score < 0) {
      return AppColor.textTertiary;
    }
    if (this.score >= 90) {
      return AppColor.seed;
    }
    if (this.score >= 60) {
      return AppColor.text;
    }
    return AppColor.error;
  }

  build() {
    Text(this.label())
      .fontSize(16)
      .fontWeight(this.score >= 90 ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.color())
      .width(52)
      .textAlign(TextAlign.End)
      .maxLines(1)
  }
}

@Component
struct FitnessNumberField {
  @Link value: string;
  placeholder: string = '';
  unit: string = '';
  min: number = 0;
  max: number = 9999;
  integer: boolean = false;
  allowNegative: boolean = false;
  maxLength: number = 6;

  private sanitize(raw: string): string {
    let out = '';
    let hasDot = false;
    for (let i = 0; i < raw.length && out.length < this.maxLength; i++) {
      const ch = raw.charAt(i);
      if (ch >= '0' && ch <= '9') {
        out += ch;
        continue;
      }
      if (!this.integer && ch === '.' && !hasDot) {
        out += ch;
        hasDot = true;
        continue;
      }
      if (this.allowNegative && ch === '-' && out.length === 0) {
        out += ch;
      }
    }
    return out;
  }

  private errorText(): string {
    const text = this.value.trim();
    if (text.length === 0) {
      return '';
    }
    const parsed = parseFloat(text);
    if (isNaN(parsed) || parsed < this.min || parsed > this.max) {
      const unitSuffix = this.unit.length > 0 ? ` ${this.unit}` : '';
      if (this.max <= 59 && this.unit !== '秒') {
        return `0–${formatBound(this.max)}`;
      }
      if (this.unit === '秒' || this.unit === '分') {
        return `${formatBound(this.min)}–${formatBound(this.max)}`;
      }
      return `${formatBound(this.min)}–${formatBound(this.max)}${unitSuffix}`;
    }
    return '';
  }

  private inputType(): InputType {
    if (this.allowNegative) {
      return InputType.Normal;
    }
    return this.integer ? InputType.Number : InputType.NUMBER_DECIMAL;
  }

  private filterPattern(): string {
    if (this.allowNegative) {
      return '[0-9.\\-]';
    }
    return this.integer ? '[0-9]' : '[0-9.]';
  }

  build() {
    Column({ space: 2 }) {
      Row({ space: 4 }) {
        TextInput({ text: this.value, placeholder: this.placeholder })
          .type(this.inputType())
          .inputFilter(this.filterPattern())
          .maxLength(this.maxLength)
          .fontSize(15)
          .fontColor(AppColor.text)
          .placeholderColor(AppColor.textTertiary)
          .textAlign(TextAlign.End)
          .backgroundColor(AppColor.surfaceVariant)
          .borderRadius(10)
          .height(40)
          .padding({ left: 10, right: 8, top: 0, bottom: 0 })
          .layoutWeight(1)
          .onChange((raw: string) => {
            this.value = this.sanitize(raw);
          })
        if (this.unit.length > 0) {
          Text(this.unit)
            .fontSize(11)
            .fontColor(AppColor.textTertiary)
            .width(26)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.errorText().length > 0) {
        Text(this.errorText())
          .fontSize(10)
          .fontColor(AppColor.error)
          .width('100%')
          .textAlign(TextAlign.End)
          .maxLines(1)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.End)
  }
}

@Component
struct FitnessScoreScale {
  score: number = 0;
  grade: FitnessTestGrade = FitnessTestGrade.FAIL;
  @State private trackWidth: number = 0;

  private fraction(): number {
    const value = this.score / FitnessTestStandard.maximumTotalScore;
    return Math.max(0, Math.min(1, value));
  }

  private bandColor(): string {
    switch (this.grade) {
      case FitnessTestGrade.FAIL:
        return AppColor.error;
      case FitnessTestGrade.PASS:
        return AppColor.warning;
      case FitnessTestGrade.GOOD:
        return '#2E7D32';
      default:
        return AppColor.seed;
    }
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        Row() {
          Row()
            .layoutWeight(60)
            .height(8)
            .backgroundColor(this.bandColor())
            .opacity(this.grade === FitnessTestGrade.FAIL ? 1 : 0.22)
          Row()
            .layoutWeight(20)
            .height(8)
            .backgroundColor(this.bandColor())
            .opacity(this.grade === FitnessTestGrade.PASS ? 1 : 0.22)
          Row()
            .layoutWeight(10)
            .height(8)
            .backgroundColor(this.bandColor())
            .opacity(this.grade === FitnessTestGrade.GOOD ? 1 : 0.22)
          Row()
            .layoutWeight(30)
            .height(8)
            .backgroundColor(this.bandColor())
            .opacity(this.grade === FitnessTestGrade.EXCELLENT ? 1 : 0.22)
        }
        .width('100%')
        .height(8)
        .borderRadius(4)
        .clip(true)
        .margin({ top: 4 })

        Row()
          .width(3)
          .height(16)
          .backgroundColor(AppColor.text)
          .borderRadius(2)
          .position({ x: Math.max(0, (this.trackWidth - 3) * this.fraction()), y: 0 })
      }
      .width('100%')
      .height(16)
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        const width = Number(newValue.width);
        if (!isNaN(width) && width > 0 && Math.abs(width - this.trackWidth) > 0.5) {
          this.trackWidth = width;
        }
      })

      Row() {
        Text('不及格').layoutWeight(60).fontSize(11).fontColor(AppColor.textTertiary).textAlign(TextAlign.Center)
        Text('及格').layoutWeight(20).fontSize(11).fontColor(AppColor.textTertiary).textAlign(TextAlign.Center)
        Text('良好').layoutWeight(10).fontSize(11).fontColor(AppColor.textTertiary).textAlign(TextAlign.Center)
        Text('优秀').layoutWeight(30).fontSize(11).fontColor(AppColor.textTertiary).textAlign(TextAlign.Center)
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
  }
}

@Entry
@Component
struct FitnessTestPage {
  @State @Watch('onInputChanged') gender: FitnessTestGender | null = null;
  @State @Watch('onInputChanged') gradeYear: FitnessTestGradeYear | null = null;

  @State @Watch('onInputChanged') heightText: string = '';
  @State @Watch('onInputChanged') weightText: string = '';
  @State @Watch('onInputChanged') vitalCapacityText: string = '';
  @State @Watch('onInputChanged') sprintText: string = '';
  @State @Watch('onInputChanged') sitAndReachText: string = '';
  @State @Watch('onInputChanged') jumpText: string = '';
  @State @Watch('onInputChanged') strengthText: string = '';
  @State @Watch('onInputChanged') enduranceMinutesText: string = '';
  @State @Watch('onInputChanged') enduranceSecondsText: string = '';

  @State result: FitnessTestResult = new FitnessTestResult();
  @State showResultSheet: boolean = false;
  @State showStandardSheet: boolean = false;

  aboutToAppear(): void {
    const detected = fitnessGradeYearForStudentNumber(AuthService.uid(), AuthService.identity(), new Date());
    if (detected !== null) {
      this.gradeYear = detected;
    }
    this.recompute();
  }

  onInputChanged(): void {
    this.recompute();
  }

  private buildInput(): FitnessTestInput {
    const input = new FitnessTestInput();
    input.gender = this.gender;
    input.gradeGroup = this.gradeYear === null ? null : fitnessGradeGroupForYear(this.gradeYear);
    input.heightCm = this.readValue(this.heightText, 100, 250);
    input.weightKg = this.readValue(this.weightText, 20, 200);
    const vital = this.readValue(this.vitalCapacityText, 500, 9999);
    input.vitalCapacityMl = vital === null ? null : Math.round(vital);
    input.sprint50mSeconds = this.readValue(this.sprintText, 4, 20);
    input.sitAndReachCm = this.readValue(this.sitAndReachText, -30, 40);
    input.standingJumpCm = this.readValue(this.jumpText, 50, 400);
    const strength = this.readValue(this.strengthText, 0, 200);
    input.upperStrengthCount = strength === null ? null : Math.round(strength);
    input.enduranceRunSeconds = this.readEnduranceSeconds();
    return input;
  }

  private readValue(text: string, min: number, max: number): number | null {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const value = parseFloat(trimmed);
    if (isNaN(value) || value < min || value > max) {
      return null;
    }
    return value;
  }

  private readEnduranceSeconds(): number | null {
    const minutes = this.readValue(this.enduranceMinutesText, 0, 30);
    const seconds = this.readValue(this.enduranceSecondsText, 0, 59);
    if (minutes === null && seconds === null) {
      return null;
    }
    const total = Math.round((minutes === null ? 0 : minutes) * 60 + (seconds === null ? 0 : seconds));
    return total <= 0 ? null : total;
  }

  private recompute(): void {
    this.result = FitnessTestStandard.evaluate(this.buildInput());
  }

  private hasAnyInput(): boolean {
    return this.gender !== null || this.gradeYear !== null ||
      this.heightText.length > 0 || this.weightText.length > 0 ||
      this.vitalCapacityText.length > 0 || this.sprintText.length > 0 ||
      this.sitAndReachText.length > 0 || this.jumpText.length > 0 ||
      this.strengthText.length > 0 || this.enduranceMinutesText.length > 0 ||
      this.enduranceSecondsText.length > 0;
  }

  private confirmReset(): void {
    if (!this.hasAnyInput()) {
      return;
    }
    AlertDialog.show({
      title: '清空全部输入？',
      message: '性别、年级与所有成绩都会被清除。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: AppColor.error,
        action: () => {
          this.resetAll();
        }
      }
    });
  }

  private resetAll(): void {
    this.gender = null;
    this.gradeYear = null;
    this.heightText = '';
    this.weightText = '';
    this.vitalCapacityText = '';
    this.sprintText = '';
    this.sitAndReachText = '';
    this.jumpText = '';
    this.strengthText = '';
    this.enduranceMinutesText = '';
    this.enduranceSecondsText = '';
    const detected = fitnessGradeYearForStudentNumber(AuthService.uid(), AuthService.identity(), new Date());
    if (detected !== null) {
      this.gradeYear = detected;
    }
    this.recompute();
  }

  private genderForDisplay(): FitnessTestGender {
    return this.gender === null ? FitnessTestGender.MALE : this.gender;
  }

  private gradeOrFail(): FitnessTestGrade {
    return this.result.grade === null ? FitnessTestGrade.FAIL : this.result.grade;
  }

  private gradeGroupOrLower(): FitnessTestGradeGroup {
    return this.gradeYear === null ? FitnessTestGradeGroup.LOWER : fitnessGradeGroupForYear(this.gradeYear);
  }

  private totalText(): string {
    return this.result.totalScore === null ? '0.0' : formatFitnessScore(this.result.totalScore);
  }

  private standardText(): string {
    return formatFitnessScore(this.result.standardScore === null ? 0 : this.result.standardScore);
  }

  private bonusText(): string {
    return this.result.bonusScore === 0 ? '0.0' : `+${formatFitnessScore(this.result.bonusScore)}`;
  }

  private scoreLabel(score: number | null): string {
    return score === null ? '—' : `${score}`;
  }

  private scoreColor(score: number | null): string {
    if (score === null) {
      return AppColor.textTertiary;
    }
    if (score >= 90) {
      return AppColor.seed;
    }
    if (score >= 60) {
      return AppColor.text;
    }
    return AppColor.error;
  }

  private bmiValueText(): string {
    if (this.result.bmi === null) {
      return '自动计算';
    }
    return formatFitnessScore(this.result.bmi);
  }

  private bmiBandText(): string {
    if (this.result.bmiBand === null) {
      return '';
    }
    return this.result.bmiBand;
  }

  private upperName(): string {
    return this.gender === null ? '引体/仰卧' : fitnessItemLabel(FitnessTestItem.UPPER_STRENGTH, this.gender);
  }

  private enduranceName(): string {
    return this.gender === null ? '耐力跑' : fitnessItemLabel(FitnessTestItem.ENDURANCE_RUN, this.gender);
  }

  private resultScoreValue(item: FitnessTestItem): number {
    const score = this.resultFor(item);
    return score === null ? -1 : score;
  }

  private resultFor(item: FitnessTestItem): number | null {
    const itemResult = this.result.resultFor(item);
    return itemResult === null ? null : itemResult.score;
  }

  private headroomList(): FitnessHeadroomItem[] {
    return fitnessHeadroom(this.result);
  }

  private bonusItems(): FitnessTestItemResult[] {
    const out: FitnessTestItemResult[] = [];
    for (const item of this.result.items) {
      if (item.bonus > 0) {
        out.push(item);
      }
    }
    return out;
  }

  private weightedText(item: FitnessTestItemResult): string {
    const weighted = item.weightedScore();
    return weighted === null ? '—' : weighted.toFixed(2);
  }

  private toggleGender(gender: FitnessTestGender): void {
    this.gender = this.gender === gender ? null : gender;
  }

  private toggleGradeYear(year: FitnessTestGradeYear): void {
    this.gradeYear = this.gradeYear === year ? null : year;
  }

  @Builder
  private identityBar() {
    Column({ space: 8 }) {
      Row() {
        Text('性别')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
          .width(48)
        Blank()
        Row({ space: 8 }) {
          ForEach(FITNESS_TEST_GENDERS, (gender: FitnessTestGender) => {
            Text(fitnessGenderLabel(gender))
              .fontSize(14)
              .fontWeight(this.gender === gender ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.gender === gender ? Color.White : AppColor.text)
              .textAlign(TextAlign.Center)
              .width(64)
              .height(34)
              .backgroundColor(this.gender === gender ? AppColor.seed : AppColor.card)
              .borderRadius(17)
              .border({ width: 1, color: this.gender === gender ? AppColor.seed : AppColor.divider })
              .onClick(() => {
                this.toggleGender(gender);
              })
          }, (gender: FitnessTestGender) => gender)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('年级')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
          .width(48)
        Blank()
        Row({ space: 6 }) {
          ForEach(FITNESS_TEST_GRADE_YEARS, (year: FitnessTestGradeYear) => {
            Text(fitnessGradeYearLabel(year))
              .fontSize(13)
              .fontWeight(this.gradeYear === year ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.gradeYear === year ? Color.White : AppColor.text)
              .textAlign(TextAlign.Center)
              .width(54)
              .height(34)
              .backgroundColor(this.gradeYear === year ? AppColor.seed : AppColor.card)
              .borderRadius(17)
              .border({ width: 1, color: this.gradeYear === year ? AppColor.seed : AppColor.divider })
              .onClick(() => {
                this.toggleGradeYear(year);
              })
          }, (year: FitnessTestGradeYear) => `${year}`)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
  }

  @Builder
  private tableHeader() {
    Row() {
      Text('指标')
        .fontSize(11)
        .fontColor(AppColor.textTertiary)
        .layoutWeight(3)
      Text('成绩')
        .fontSize(11)
        .fontColor(AppColor.textTertiary)
        .layoutWeight(4)
      Text('得分')
        .fontSize(11)
        .fontColor(AppColor.textTertiary)
        .width(52)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ bottom: 2 })
  }

  @Builder
  private metricTable() {
    Column() {
      this.tableHeader()

      Row() {
        Text('身高')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $heightText, placeholder: '', unit: 'cm',
            min: 100, max: 250, integer: false, allowNegative: false, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: -1 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text('体重')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $weightText, placeholder: '', unit: 'kg',
            min: 20, max: 200, integer: false, allowNegative: false, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: -1 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text('体重指数')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column({ space: 2 }) {
          if (this.result.bmi === null) {
            Text('自动计算')
              .fontSize(13)
              .fontColor(AppColor.textTertiary)
              .width('100%')
              .textAlign(TextAlign.End)
          } else {
            Row({ space: 6 }) {
              Blank()
              Text(this.bmiValueText())
                .fontSize(16)
                .fontColor(AppColor.text)
              if (this.result.bmiBand !== null) {
                Text(this.bmiBandText())
                  .fontSize(11)
                  .fontColor(AppColor.textTertiary)
              }
            }
            .width('100%')
          }
        }
        .layoutWeight(4)
        .alignItems(HorizontalAlign.End)
        .padding({ top: 6, bottom: 6 })
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.BMI) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text('肺活量')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $vitalCapacityText, placeholder: '', unit: 'ml',
            min: 500, max: 9999, integer: true, allowNegative: false, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.VITAL_CAPACITY) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text('50 米跑')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $sprintText, placeholder: '', unit: '秒',
            min: 4, max: 20, integer: false, allowNegative: false, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.SPRINT_50M) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text('坐位体前屈')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $sitAndReachText, placeholder: '', unit: '厘米',
            min: -30, max: 40, integer: false, allowNegative: true, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.SIT_AND_REACH) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text('立定跳远')
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $jumpText, placeholder: '', unit: '厘米',
            min: 50, max: 400, integer: true, allowNegative: false, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.STANDING_JUMP) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text(this.upperName())
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Column() {
          FitnessNumberField({
            value: $strengthText, placeholder: '', unit: '次',
            min: 0, max: 200, integer: true, allowNegative: false, maxLength: 6
          })
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.UPPER_STRENGTH) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Row() {
        Text(this.enduranceName())
          .fontSize(14)
          .fontColor(AppColor.text)
          .layoutWeight(3)
          .maxLines(2)
        Row({ space: 4 }) {
          Column() {
            FitnessNumberField({
              value: $enduranceMinutesText, placeholder: '', unit: '分',
              min: 0, max: 30, integer: true, allowNegative: false, maxLength: 2
            })
          }
          .layoutWeight(1)
          Column() {
            FitnessNumberField({
              value: $enduranceSecondsText, placeholder: '', unit: '秒',
              min: 0, max: 59, integer: true, allowNegative: false, maxLength: 2
            })
          }
          .layoutWeight(1)
        }
        .layoutWeight(4)
        FitnessScoreCell({ score: this.resultScoreValue(FitnessTestItem.ENDURANCE_RUN) })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 4, bottom: 4 })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 8 })
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
  }

  @Builder
  private resultBar() {
    Column() {
      Divider()
        .color(AppColor.divider)
        .strokeWidth(1)
      Row() {
        if (this.gender === null || this.gradeYear === null) {
          Text('先选择性别与年级')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
        } else if (!this.result.isComplete()) {
          Row({ space: 8 }) {
            Text(`${this.result.scoredItemCount()} / 7`)
              .fontSize(20)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
            Text('项已填')
              .fontSize(14)
              .fontColor(AppColor.textSecondary)
          }
          .alignItems(VerticalAlign.Center)
        } else {
          Row({ space: 8 }) {
            Text(this.totalText())
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
            FitnessGradeChip({ grade: this.gradeOrFail(), compact: true })
          }
          .alignItems(VerticalAlign.Center)
        }
        Blank()
        if (this.result.isComplete() && this.gender !== null) {
          Text('明细')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.seed)
          Text('›')
            .fontSize(20)
            .fontColor(AppColor.seed)
            .margin({ left: 2 })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (this.result.isComplete() && this.gender !== null) {
          this.showResultSheet = true;
        }
      })
    }
    .width('100%')
    .backgroundColor(AppColor.card)
  }

  @Builder
  private resultSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.32)')
        .onClick(() => {
          this.showResultSheet = false;
        })

      Column() {
        Row() {
          Text('体测结果')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Blank()
          Text('关闭')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .padding({ left: 12, top: 6, bottom: 6 })
            .onClick(() => {
              this.showResultSheet = false;
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 8 })

        Scroll() {
          Column({ space: 0 }) {
            Row({ space: 10 }) {
              Text(this.totalText())
                .fontSize(38)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.text)
              FitnessGradeChip({ grade: this.gradeOrFail(), compact: false })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row().height(14)

            FitnessScoreScale({
              score: this.result.totalScore === null ? 0 : this.result.totalScore,
              grade: this.gradeOrFail()
            })

            Row().height(14)

            Row({ space: 14 }) {
              Row({ space: 4 }) {
                Text('标准分')
                  .fontSize(12)
                  .fontColor(AppColor.textSecondary)
                Text(this.standardText())
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColor.text)
              }
              Row({ space: 4 }) {
                Text('附加分')
                  .fontSize(12)
                  .fontColor(AppColor.textSecondary)
                Text(this.bonusText())
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColor.text)
              }
              Row({ space: 4 }) {
                Text('满分')
                  .fontSize(12)
                  .fontColor(AppColor.textSecondary)
                Text('120')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColor.text)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.headroomList().length > 0) {
              Row().height(22)
              Text('提升空间')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
                .width('100%')
              Text('单项拉满还能增加的分值')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .width('100%')
                .margin({ top: 2, bottom: 6 })
              ForEach(this.headroomList().slice(0, 4), (entry: FitnessHeadroomItem) => {
                Row() {
                  Text(fitnessItemLabel(entry.item, this.genderForDisplay()))
                    .fontSize(14)
                    .fontColor(AppColor.text)
                    .layoutWeight(1)
                  Text(`+${formatFitnessScore(entry.gain)} 分`)
                    .fontSize(14)
                    .fontColor(AppColor.seed)
                    .fontWeight(FontWeight.Medium)
                }
                .width('100%')
                .padding({ top: 5, bottom: 5 })
              }, (entry: FitnessHeadroomItem) => `${entry.item}`)
            }

            Row().height(22)
            Text('计分明细')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .width('100%')
              .margin({ bottom: 6 })

            Row() {
              Text('单项')
                .fontSize(11)
                .fontColor(AppColor.textTertiary)
                .layoutWeight(4)
              Text('得分')
                .fontSize(11)
                .fontColor(AppColor.textTertiary)
                .layoutWeight(2)
                .textAlign(TextAlign.End)
              Text('权重')
                .fontSize(11)
                .fontColor(AppColor.textTertiary)
                .layoutWeight(2)
                .textAlign(TextAlign.End)
              Text('加权分')
                .fontSize(11)
                .fontColor(AppColor.textTertiary)
                .layoutWeight(3)
                .textAlign(TextAlign.End)
            }
            .width('100%')

            ForEach(this.result.items, (item: FitnessTestItemResult) => {
              Row() {
                Text(fitnessItemLabel(item.item, this.genderForDisplay()))
                  .fontSize(13)
                  .fontColor(AppColor.text)
                  .layoutWeight(4)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.scoreLabel(item.score))
                  .fontSize(13)
                  .fontColor(this.scoreColor(item.score))
                  .layoutWeight(2)
                  .textAlign(TextAlign.End)
                Text(`${fitnessItemWeightPercent(item.item)}%`)
                  .fontSize(13)
                  .fontColor(AppColor.textSecondary)
                  .layoutWeight(2)
                  .textAlign(TextAlign.End)
                Text(this.weightedText(item))
                  .fontSize(13)
                  .fontColor(AppColor.text)
                  .layoutWeight(3)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ top: 7 })
            }, (item: FitnessTestItemResult) => `${item.item}`)

            if (this.bonusItems().length > 0) {
              Row().height(10)
              Divider().color(AppColor.divider)
              ForEach(this.bonusItems(), (item: FitnessTestItemResult) => {
                Row() {
                  Text(`附加 · ${fitnessItemLabel(item.item, this.genderForDisplay())}`)
                    .fontSize(13)
                    .fontColor(AppColor.text)
                    .layoutWeight(1)
                  Text(`+${item.bonus}`)
                    .fontSize(13)
                    .fontColor(AppColor.seed)
                    .fontWeight(FontWeight.Medium)
                }
                .width('100%')
                .padding({ top: 8 })
              }, (item: FitnessTestItemResult) => `bonus-${item.item}`)
            }

            Text(`使用${fitnessGradeGroupLabel(this.gradeGroupOrLower())}评分表。依据《国家学生体质健康标准（2014 年修订）》；实际成绩与等级以学校组织测试和认定结果为准。`)
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
              .lineHeight(18)
              .width('100%')
              .margin({ top: 22, bottom: 24 })
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('82%')
      .backgroundColor(AppColor.card)
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private standardSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.32)')
        .onClick(() => {
          this.showStandardSheet = false;
        })

      Column() {
        Row() {
          Text('评分标准')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Blank()
          Text('关闭')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .padding({ left: 12, top: 6, bottom: 6 })
            .onClick(() => {
              this.showStandardSheet = false;
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 10 })

        Scroll() {
          Column() {
            Text('单项与权重')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .width('100%')
              .margin({ bottom: 8 })

            Row() {
              Text('体重指数（BMI）').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('15%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('肺活量').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('15%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('50 米跑').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('20%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('坐位体前屈').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('10%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('立定跳远').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('10%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('引体向上 / 一分钟仰卧起坐').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('10%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('1000 米跑 / 800 米跑').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('20%').fontSize(14).fontColor(AppColor.text)
            }.width('100%').padding({ top: 4, bottom: 4 })

            Row().height(20)
            Text('等级')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .width('100%')
              .margin({ bottom: 8 })

            Row() {
              Text('优秀').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('90.0 分及以上').fontSize(14).fontColor(AppColor.textSecondary)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('良好').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('80.0 ～ 89.9 分').fontSize(14).fontColor(AppColor.textSecondary)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('及格').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('60.0 ～ 79.9 分').fontSize(14).fontColor(AppColor.textSecondary)
            }.width('100%').padding({ top: 4, bottom: 4 })
            Row() {
              Text('不及格').fontSize(14).fontColor(AppColor.text).layoutWeight(1)
              Text('59.9 分及以下').fontSize(14).fontColor(AppColor.textSecondary)
            }.width('100%').padding({ top: 4, bottom: 4 })

            Row().height(20)
            Text('加分')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .width('100%')
              .margin({ bottom: 8 })
            Text('男生：引体向上、1000 米跑；女生：一分钟仰卧起坐、800 米跑。成绩超过该项 100 分标准后按次数或秒数加分，每项最多 10 分，学年总分满分 120 分。')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .lineHeight(20)
              .width('100%')

            Row().height(20)
            Text('依据《国家学生体质健康标准（2014 年修订）》大学阶段评分表。实际成绩与等级以学校组织测试和认定结果为准。')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .lineHeight(20)
              .width('100%')
              .margin({ bottom: 26 })
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('78%')
      .backgroundColor(AppColor.card)
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      Column() {
        Row() {
          Text('‹')
            .fontSize(30)
            .fontColor(AppColor.text)
            .width(40)
            .height(40)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              router.back();
            })
          Text('体测计算器')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
            .layoutWeight(1)
            .padding({ left: 4 })
          Text('标准')
            .fontSize(14)
            .fontColor(AppColor.seed)
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .onClick(() => {
              this.showStandardSheet = true;
            })
          Text('清空')
            .fontSize(14)
            .fontColor(this.hasAnyInput() ? AppColor.error : AppColor.textTertiary)
            .opacity(this.hasAnyInput() ? 1 : 0.45)
            .padding({ left: 8, right: 10, top: 8, bottom: 8 })
            .onClick(() => {
              if (this.hasAnyInput()) {
                this.confirmReset();
              }
            })
        }
        .width('100%')
        .padding({ left: 8, right: 6, top: 8, bottom: 4 })
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column({ space: 8 }) {
            this.identityBar()
            this.metricTable()
            Blank().height(16)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        this.resultBar()
      }
      .width('100%')
      .height('100%')

      if (this.showResultSheet) {
        this.resultSheet()
      }
      if (this.showStandardSheet) {
        this.standardSheet()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}