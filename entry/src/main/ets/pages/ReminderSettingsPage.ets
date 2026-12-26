import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { CourseReminderService, CourseReminderSettings, ReminderRefreshResult } from '../services/CourseReminderService';

const ADVANCE_OPTIONS: number[] = [5, 10, 15, 20, 30, 45, 60, 90, 120];

@Entry
@Component
struct ReminderSettingsPage {
  @State reminderEnabled: boolean = true;
  @State advance: number = 20;
  @State calendarGranted: boolean = false;
  @State busy: boolean = false;
  @State result: ReminderRefreshResult = new ReminderRefreshResult();
  @State showAdvanceSheet: boolean = false;

  aboutToAppear(): void {
    const settings = CourseReminderService.loadSettings();
    this.reminderEnabled = settings.enabled;
    this.advance = settings.advance;
  }

  onPageShow(): void {
    this.refreshState(false);
  }

  private context(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 1800 });
  }

  private async refreshState(requestPermission: boolean): Promise<void> {
    this.busy = true;
    this.calendarGranted = CourseReminderService.hasCalendarPermission();
    const res = await CourseReminderService.refresh(this.context(), requestPermission);
    this.calendarGranted = CourseReminderService.hasCalendarPermission();
    this.result = res;
    this.busy = false;
  }

  private saveSettings(): void {
    const settings = new CourseReminderSettings();
    settings.enabled = this.reminderEnabled;
    settings.advance = this.advance;
    CourseReminderService.saveSettings(settings);
  }

  private async onToggle(next: boolean): Promise<void> {
    this.reminderEnabled = next;
    this.saveSettings();
    await this.refreshState(next);
  }

  private async chooseAdvance(minutes: number): Promise<void> {
    this.advance = minutes;
    this.showAdvanceSheet = false;
    this.saveSettings();
    await this.refreshState(false);
  }

  private async requestPermission(): Promise<void> {
    this.busy = true;
    await CourseReminderService.requestCalendarPermission(this.context());
    this.busy = false;
    await this.refreshState(false);
    if (!this.calendarGranted) {
      this.toast('日历权限仍未开启，请在系统设置中允许 MyCHU 读写日历');
    }
  }

  @Builder
  private advanceSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.32)')
        .onClick(() => {
          this.showAdvanceSheet = false;
        })

      Column({ space: 14 }) {
        Row() {
          Text('提前多久提醒？')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Blank()
          Text('关闭')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .onClick(() => {
              this.showAdvanceSheet = false;
            })
        }
        .width('100%')

        Text('可设置 5–120 分钟，默认提前 20 分钟。')
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(ADVANCE_OPTIONS, (minutes: number) => {
            Text(`${minutes} 分钟`)
              .fontSize(13)
              .fontWeight(this.advance === minutes ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.advance === minutes ? Color.White : AppColor.text)
              .textAlign(TextAlign.Center)
              .width('30%')
              .height(42)
              .margin({ right: '3%', bottom: 10 })
              .backgroundColor(this.advance === minutes ? AppColor.seed : AppColor.surfaceVariant)
              .borderRadius(12)
              .onClick(() => {
                this.chooseAdvance(minutes);
              })
          }, (minutes: number) => `${minutes}`)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(AppColor.card)
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private statusCard() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Text(this.result.ok ? '✓' : '!')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.result.ok ? '#1F8A4C' : '#B56500')
          .width(28)
          .height(28)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.result.ok ? '#E8F6ED' : '#FFF3DF')
          .borderRadius(14)
        Column({ space: 2 }) {
          Text(this.busy ? '正在校准提醒…' : (this.result.message.length > 0 ? this.result.message : '正在读取提醒状态'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
          if (this.result.reason === 'no-calendar') {
            Text('先打开一次校历，应用才能把课表周次换算成具体上课日期。')
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
              .lineHeight(18)
          } else if (this.result.ok && this.result.reason === 'ok') {
            Text('提醒会出现在系统日历中，到点由系统日历通知；打开应用时会自动校准未来课程。')
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
              .lineHeight(18)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      if (this.result.reason === 'no-calendar') {
        Button('打开校历')
          .fontSize(13)
          .fontColor(AppColor.seed)
          .backgroundColor(AppColor.brandLight)
          .height(38)
          .borderRadius(12)
          .width('100%')
          .onClick(() => {
            router.pushUrl({ url: 'pages/CalendarPage' });
          })
      } else if (this.result.reason === 'error') {
        Button('重新校准')
          .fontSize(13)
          .fontColor(AppColor.seed)
          .backgroundColor(AppColor.brandLight)
          .height(38)
          .borderRadius(12)
          .width('100%')
          .enabled(!this.busy)
          .onClick(() => {
            this.refreshState(false);
          })
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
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
          Text('课前提醒')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
            .layoutWeight(1)
            .padding({ left: 4 })
          Blank().width(40)
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 8, bottom: 4 })

        Scroll() {
          Column({ space: 12 }) {
            if (!this.calendarGranted) {
              Column({ space: 10 }) {
                Row({ space: 8 }) {
                  Text('!')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#B56500')
                    .width(26)
                    .height(26)
                    .textAlign(TextAlign.Center)
                    .backgroundColor('#FFF3DF')
                    .borderRadius(13)
                  Column({ space: 2 }) {
                    Text('日历权限未开启')
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(AppColor.text)
                    Text('授权读写日历后，才能把课程提醒写入系统日历。')
                      .fontSize(12)
                      .fontColor(AppColor.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                Button('去授权日历')
                  .fontSize(13)
                  .fontColor(Color.White)
                  .backgroundColor(AppColor.seed)
                  .height(38)
                  .borderRadius(12)
                  .width('100%')
                  .enabled(!this.busy)
                  .onClick(() => {
                    this.requestPermission();
                  })
              }
              .width('100%')
              .padding(14)
              .backgroundColor('#FFF9EE')
              .borderRadius(AppSize.cardRadius)
            }

            Column() {
              Row({ space: 12 }) {
                Column({ space: 3 }) {
                  Text('课前提醒')
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColor.text)
                  Text('提醒上课时间和教室')
                    .fontSize(12)
                    .fontColor(AppColor.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.reminderEnabled })
                  .selectedColor(AppColor.seed)
                  .enabled(!this.busy)
                  .onChange((value: boolean) => {
                    if (value !== this.reminderEnabled) {
                      this.onToggle(value);
                    }
                  })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14, left: 16, right: 16 })

              Divider().color(AppColor.divider).margin({ left: 16, right: 16 })

              Row() {
                Column({ space: 3 }) {
                  Text('提前时间')
                    .fontSize(15)
                    .fontColor(AppColor.text)
                  Text('上课前多久收到提醒')
                    .fontSize(12)
                    .fontColor(AppColor.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Text(`${this.advance} 分钟`)
                  .fontSize(14)
                  .fontColor(this.reminderEnabled ? AppColor.seed : AppColor.textTertiary)
                Text(' ›')
                  .fontSize(18)
                  .fontColor(AppColor.textTertiary)
              }
              .width('100%')
              .padding({ top: 14, bottom: 14, left: 16, right: 16 })
              .enabled(this.reminderEnabled && !this.busy)
              .opacity(this.reminderEnabled ? 1 : 0.5)
              .onClick(() => {
                if (this.reminderEnabled && !this.busy) {
                  this.showAdvanceSheet = true;
                }
              })
            }
            .width('100%')
            .backgroundColor(AppColor.card)
            .borderRadius(AppSize.cardRadius)

            this.statusCard()

            Column({ space: 6 }) {
              Text('提醒说明')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
                .width('100%')
              Text('· 提前时间可选 5、10、15、20、30、45、60、90、120 分钟，默认提前 20 分钟。')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .lineHeight(19)
                .width('100%')
              Text('· 通过系统日历写入课程和提醒，最多预排未来 14 天内的 64 条课程提醒，到点即使未打开应用也会提示。')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .lineHeight(19)
                .width('100%')
              Text('· 手动添加、编辑或删除课程，以及刷新教务课表后，会自动重新校准提醒。')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .lineHeight(19)
                .width('100%')
              Text('· 首次使用需要允许 MyCHU 读写日历；关闭提醒或退出登录会自动清理 MyCHU 写入的日程。')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .lineHeight(19)
                .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor(AppColor.card)
            .borderRadius(AppSize.cardRadius)

            Blank().height(30)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')

      if (this.showAdvanceSheet) {
        this.advanceSheet()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}