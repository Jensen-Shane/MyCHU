import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { ScheduleEntry, PersonalSchedule } from '../model/Schedule';
import { ScheduleStore } from '../services/ScheduleStore';
import { CourseReminderService } from '../services/CourseReminderService';

const WEEKDAY_LABELS: string[] = ['一', '二', '三', '四', '五', '六', '日'];
const PERIOD_START_TIMES: string[] = ['08:30', '09:20', '10:25', '11:15', '14:00', '14:50', '15:55', '16:45', '19:00', '19:50', '20:40'];
const PERIOD_END_TIMES: string[] = ['09:15', '10:05', '11:10', '12:00', '14:45', '15:35', '16:40', '17:30', '19:45', '20:35', '21:25'];
const MAX_PERIOD: number = 11;

function parseWeeks(raw: string, maxWeek: number): number[] | null {
  const text = raw.trim();
  if (text.length === 0) {
    return [];
  }
  const normalized = text
    .replace(/周/g, '')
    .replace(/，/g, ',')
    .replace(/、/g, ',')
    .replace(/；/g, ',')
    .replace(/;/g, ',')
    .replace(/～/g, '-')
    .replace(/~/g, '-');
  const values: number[] = [];
  const parts = normalized.split(',');
  for (let i = 0; i < parts.length; i++) {
    const item = parts[i].trim();
    if (item.length === 0) {
      continue;
    }
    const rangeMatch = /^(\d+)\s*-\s*(\d+)$/.exec(item);
    if (rangeMatch !== null) {
      const begin = parseInt(rangeMatch[1], 10);
      const end = parseInt(rangeMatch[2], 10);
      if (isNaN(begin) || isNaN(end) || begin < 1 || end < begin || end > maxWeek) {
        return null;
      }
      for (let week = begin; week <= end; week++) {
        if (values.indexOf(week) < 0) {
          values.push(week);
        }
      }
    } else {
      const week = parseInt(item, 10);
      if (isNaN(week) || `${week}` !== item || week < 1 || week > maxWeek) {
        return null;
      }
      if (values.indexOf(week) < 0) {
        values.push(week);
      }
    }
  }
  values.sort((a: number, b: number) => a - b);
  return values;
}

function normalizedWeeksText(weeks: number[]): string {
  if (weeks.length === 0) {
    return '';
  }
  const ranges: string[] = [];
  let start = weeks[0];
  let previous = start;
  for (let i = 1; i < weeks.length; i++) {
    const week = weeks[i];
    if (week === previous + 1) {
      previous = week;
      continue;
    }
    ranges.push(start === previous ? `${start}` : `${start}-${previous}`);
    start = week;
    previous = week;
  }
  ranges.push(start === previous ? `${start}` : `${start}-${previous}`);
  return ranges.join(',');
}

function weekdayLabel(day: number): string {
  const index = Math.max(0, Math.min(6, day - 1));
  return WEEKDAY_LABELS[index];
}

@Entry
@Component
struct ScheduleEditPage {
  @State isEditing: boolean = false;
  @State name: string = '';
  @State teacher: string = '';
  @State location: string = '';
  @State weeksText: string = '';
  @State weekday: number = 1;
  @State startPeriod: number = 1;
  @State endPeriod: number = 2;
  @State maxWeek: number = 26;
  @State saving: boolean = false;
  private original: ScheduleEntry | null = null;

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, Object>;
    if (params !== null && params !== undefined) {
      const maxObj = params['maxWeek'];
      if (typeof maxObj === 'number') {
        const m = Math.floor(maxObj as number);
        if (m >= 1 && m <= 30) {
          this.maxWeek = m;
        }
      }
      const entryObj = params['entryJson'];
      if (typeof entryObj === 'string' && (entryObj as string).length > 0) {
        try {
          const parsed = JSON.parse(entryObj as string) as Record<string, Object>;
          this.original = ScheduleEntry.fromJson(parsed);
          this.isEditing = true;
          this.name = this.original.courseName;
          this.teacher = this.original.teacher;
          this.location = this.original.location;
          this.weeksText = normalizedWeeksText(this.original.weeks);
          this.weekday = Math.max(1, Math.min(7, this.original.weekday));
          this.startPeriod = Math.max(1, Math.min(MAX_PERIOD, this.original.startPeriod));
          this.endPeriod = Math.max(this.startPeriod, Math.min(MAX_PERIOD, this.original.endPeriod));
        } catch (e) {
          this.original = null;
          this.isEditing = false;
        }
      }
    }
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 1800 });
  }

  private periodTimeText(start: number, end: number): string {
    const s = PERIOD_START_TIMES[Math.max(0, Math.min(MAX_PERIOD - 1, start - 1))];
    const e = PERIOD_END_TIMES[Math.max(0, Math.min(MAX_PERIOD - 1, end - 1))];
    return `${s}–${e}`;
  }

  private previewText(): string {
    let weekLabel = '每周';
    if (this.weeksText.trim().length > 0) {
      const parsed = parseWeeks(this.weeksText, this.maxWeek);
      if (parsed === null) {
        weekLabel = '周次格式有误';
      } else if (parsed.length === 0) {
        weekLabel = '每周';
      } else {
        weekLabel = `第 ${normalizedWeeksText(parsed)} 周`;
      }
    }
    const periodRange = this.startPeriod === this.endPeriod ? `第${this.startPeriod}节` : `第${this.startPeriod}-${this.endPeriod}节`;
    return `周${weekdayLabel(this.weekday)} ${periodRange} · ${this.periodTimeText(this.startPeriod, this.endPeriod)} · ${weekLabel}`;
  }

  private buildEntry(): ScheduleEntry | null {
    const courseName = this.name.trim();
    if (courseName.length === 0) {
      this.toast('请填写课程名');
      return null;
    }
    const weeks = parseWeeks(this.weeksText, this.maxWeek);
    if (weeks === null) {
      this.toast(`周次格式不正确，请输入 1-${this.maxWeek} 之间的周次，例如 1-8 或 1,3,5`);
      return null;
    }
    if (this.startPeriod > this.endPeriod) {
      this.toast('结束节次不能早于开始节次');
      return null;
    }
    let candidate: ScheduleEntry;
    if (this.original !== null) {
      candidate = ScheduleStore.cloneEntry(this.original);
    } else {
      candidate = new ScheduleEntry();
      const localId = `local-${Date.now()}`;
      candidate.sourceId = localId;
      candidate.courseSequence = localId;
    }
    candidate.courseName = courseName;
    candidate.teacher = this.teacher.trim();
    candidate.location = this.location.trim();
    candidate.weekday = this.weekday;
    candidate.startPeriod = this.startPeriod;
    candidate.endPeriod = this.endPeriod;
    candidate.weeks = weeks;
    candidate.weeksText = normalizedWeeksText(weeks);
    return candidate;
  }

  private requestSave(): void {
    if (this.saving) {
      return;
    }
    const candidate = this.buildEntry();
    if (candidate === null) {
      return;
    }
    const schedule = ScheduleStore.loadSchedule();
    if (schedule !== null) {
      const conflicts = ScheduleStore.findConflicts(schedule, candidate, this.original);
      if (conflicts.length > 0) {
        const first = conflicts[0];
        const firstRange = first.startPeriod === first.endPeriod ? `第${first.startPeriod}节` : `第${first.startPeriod}-${first.endPeriod}节`;
        let message = `与「${first.displayName()}」时间冲突：周${weekdayLabel(first.weekday)} ${firstRange}`;
        if (conflicts.length > 1) {
          message += `，另有 ${conflicts.length - 1} 门课程同样冲突`;
        }
        message += '。仍然保存吗？';
        AlertDialog.show({
          title: '课程时间冲突',
          message: message,
          primaryButton: {
            value: '取消',
            action: () => {
            }
          },
          secondaryButton: {
            value: '仍然保存',
            fontColor: AppColor.seed,
            action: () => {
              this.performSave(candidate);
            }
          }
        });
        return;
      }
    }
    this.performSave(candidate);
  }

  private performSave(candidate: ScheduleEntry): void {
    this.saving = true;
    const ok = ScheduleStore.saveUserEntry(this.original, candidate);
    this.saving = false;
    if (!ok) {
      this.toast('保存失败，请先在课表页导入教务课表');
      return;
    }
    CourseReminderService.refresh();
    this.toast(this.isEditing ? '已保存修改' : '已添加到课表');
    router.back();
  }

  private requestDelete(): void {
    if (this.original === null || this.saving) {
      return;
    }
    const isLocal = ScheduleStore.isLocalEntry(this.original);
    AlertDialog.show({
      title: '删除这门课程？',
      message: isLocal ? '这会从你的个人课表中移除这门手动添加的课程。' : '删除只影响你的个人课表，之后可以通过“恢复教务课表”找回。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: AppColor.error,
        action: () => {
          this.performDelete();
        }
      }
    });
  }

  private performDelete(): void {
    if (this.original === null) {
      return;
    }
    this.saving = true;
    const ok = ScheduleStore.deleteUserEntry(this.original);
    this.saving = false;
    if (!ok) {
      this.toast('删除失败，请重试');
      return;
    }
    CourseReminderService.refresh();
    this.toast('已删除课程');
    router.back();
  }

  @Builder
  private fieldLabel(text: string, hint: string) {
    Row({ space: 6 }) {
      Text(text)
        .fontSize(13)
        .fontColor(AppColor.textSecondary)
      if (hint.length > 0) {
        Text(hint)
          .fontSize(11)
          .fontColor(AppColor.textTertiary)
      }
    }
    .width('100%')
  }

  build() {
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
        Text(this.isEditing ? '编辑课程' : '添加课程')
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
          .layoutWeight(1)
          .padding({ left: 4 })
        if (this.isEditing) {
          Text('删除')
            .fontSize(14)
            .fontColor(AppColor.error)
            .padding({ left: 10, right: 12, top: 8, bottom: 8 })
            .onClick(() => {
              this.requestDelete();
            })
        } else {
          Blank().width(40)
        }
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 4 })

      Scroll() {
        Column({ space: 14 }) {
          // 课程信息
          Column({ space: 8 }) {
            this.fieldLabel('课程名', '必填')
            TextInput({ text: this.name, placeholder: '例如 高等数学' })
              .height(46)
              .fontSize(15)
              .backgroundColor(AppColor.surfaceVariant)
              .borderRadius(12)
              .padding({ left: 14, right: 14 })
              .onChange((value: string) => {
                this.name = value;
              })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          Column({ space: 10 }) {
            this.fieldLabel('教师', '选填')
            TextInput({ text: this.teacher, placeholder: '例如 张老师' })
              .height(44)
              .fontSize(14)
              .backgroundColor(AppColor.surfaceVariant)
              .borderRadius(12)
              .padding({ left: 14, right: 14 })
              .onChange((value: string) => {
                this.teacher = value;
              })
            this.fieldLabel('地点', '选填')
            TextInput({ text: this.location, placeholder: '例如 WH1201' })
              .height(44)
              .fontSize(14)
              .backgroundColor(AppColor.surfaceVariant)
              .borderRadius(12)
              .padding({ left: 14, right: 14 })
              .onChange((value: string) => {
                this.location = value;
              })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          // 星期
          Column({ space: 10 }) {
            this.fieldLabel('星期', '')
            Row({ space: 6 }) {
              ForEach(WEEKDAY_LABELS, (label: string, index: number) => {
                Text(label)
                  .fontSize(14)
                  .fontWeight(this.weekday === index + 1 ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.weekday === index + 1 ? Color.White : AppColor.textSecondary)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .height(40)
                  .backgroundColor(this.weekday === index + 1 ? AppColor.seed : AppColor.surfaceVariant)
                  .borderRadius(10)
                  .onClick(() => {
                    this.weekday = index + 1;
                  })
              }, (label: string, index: number) => `day-${index}`)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          // 节次
          Column({ space: 10 }) {
            this.fieldLabel('节次', '')
            Row({ space: 10 }) {
              Text('开始')
                .fontSize(13)
                .fontColor(AppColor.textSecondary)
                .width(40)
              Text('−')
                .fontSize(20)
                .fontColor(this.startPeriod > 1 ? AppColor.text : AppColor.textTertiary)
                .width(38)
                .height(38)
                .textAlign(TextAlign.Center)
                .backgroundColor(AppColor.surfaceVariant)
                .borderRadius(10)
                .onClick(() => {
                  if (this.startPeriod > 1) {
                    this.startPeriod--;
                    if (this.endPeriod < this.startPeriod) {
                      this.endPeriod = this.startPeriod;
                    }
                  }
                })
              Text(`第 ${this.startPeriod} 节`)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
                .width(72)
                .textAlign(TextAlign.Center)
              Text('＋')
                .fontSize(18)
                .fontColor(this.startPeriod < MAX_PERIOD ? AppColor.text : AppColor.textTertiary)
                .width(38)
                .height(38)
                .textAlign(TextAlign.Center)
                .backgroundColor(AppColor.surfaceVariant)
                .borderRadius(10)
                .onClick(() => {
                  if (this.startPeriod < MAX_PERIOD) {
                    this.startPeriod++;
                    if (this.endPeriod < this.startPeriod) {
                      this.endPeriod = this.startPeriod;
                    }
                  }
                })
            }
            .width('100%')
            Row({ space: 10 }) {
              Text('结束')
                .fontSize(13)
                .fontColor(AppColor.textSecondary)
                .width(40)
              Text('−')
                .fontSize(20)
                .fontColor(this.endPeriod > this.startPeriod ? AppColor.text : AppColor.textTertiary)
                .width(38)
                .height(38)
                .textAlign(TextAlign.Center)
                .backgroundColor(AppColor.surfaceVariant)
                .borderRadius(10)
                .onClick(() => {
                  if (this.endPeriod > this.startPeriod) {
                    this.endPeriod--;
                  }
                })
              Text(`第 ${this.endPeriod} 节`)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
                .width(72)
                .textAlign(TextAlign.Center)
              Text('＋')
                .fontSize(18)
                .fontColor(this.endPeriod < MAX_PERIOD ? AppColor.text : AppColor.textTertiary)
                .width(38)
                .height(38)
                .textAlign(TextAlign.Center)
                .backgroundColor(AppColor.surfaceVariant)
                .borderRadius(10)
                .onClick(() => {
                  if (this.endPeriod < MAX_PERIOD) {
                    this.endPeriod++;
                  }
                })
            }
            .width('100%')
            Text(this.periodTimeText(this.startPeriod, this.endPeriod))
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          // 周次
          Column({ space: 8 }) {
            this.fieldLabel('周次', `本学期最多 ${this.maxWeek} 周`)
            TextInput({ text: this.weeksText, placeholder: '例如 1-8,10；留空表示每周' })
              .height(46)
              .fontSize(14)
              .backgroundColor(AppColor.surfaceVariant)
              .borderRadius(12)
              .padding({ left: 14, right: 14 })
              .onChange((value: string) => {
                this.weeksText = value;
              })
            Text(`支持 1-8、1,3,5；留空表示每周都有课`)
              .fontSize(11.5)
              .fontColor(AppColor.textTertiary)
              .width('100%')
            Text(this.previewText())
              .fontSize(12.5)
              .fontColor(AppColor.seed)
              .width('100%')
              .padding({ top: 4 })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          Button(this.isEditing ? '保存修改' : '添加到课表')
            .width('100%')
            .height(48)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(AppColor.seed)
            .borderRadius(14)
            .enabled(!this.saving)
            .onClick(() => {
              this.requestSave();
            })

          Text('手动添加和修改的课程只保存在本机，刷新教务课表后仍会保留。')
            .fontSize(11.5)
            .fontColor(AppColor.textTertiary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ bottom: 18 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 6, bottom: 24 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}