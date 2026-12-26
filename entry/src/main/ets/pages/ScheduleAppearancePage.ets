import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { fileUri, picker } from '@kit.CoreFileKit';
import { AppColor, AppSize } from '../common/Theme';
import {
  SCHEDULE_CUSTOM_COLORS,
  SCHEDULE_PALETTES,
  ScheduleAppearance,
  SchedulePaletteOption
} from '../model/ScheduleAppearance';
import { ScheduleAppearanceStore } from '../services/ScheduleAppearanceStore';

const PREVIEW_START: string[] = ['08:30', '09:20', '10:25', '11:15', '14:00'];
const PREVIEW_WEEKDAYS: string[] = ['一', '二', '三', '四', '五', '六', '日'];

class PreviewSample {
  slot: number = 0;
  day: number = 1;
  start: number = 1;
  len: number = 2;
  name: string = '';
  room: string = '';
  nonCurrent: boolean = false;

  constructor(slot: number, day: number, start: number, len: number, name: string, room: string, nonCurrent: boolean) {
    this.slot = slot;
    this.day = day;
    this.start = start;
    this.len = len;
    this.name = name;
    this.room = room;
    this.nonCurrent = nonCurrent;
  }
}

const PREVIEW_SAMPLES: PreviewSample[] = [
  new PreviewSample(0, 1, 1, 2, '高等数学', 'WH1201', false),
  new PreviewSample(1, 2, 2, 2, '大学英语', 'WH2303', true),
  new PreviewSample(2, 3, 1, 3, '程序设计', 'WH1102', false),
  new PreviewSample(3, 4, 2, 2, '大学物理', 'WH3405', false),
  new PreviewSample(4, 7, 1, 2, '理论力学', 'WH1202', false)
];

class BackgroundSwatch {
  label: string = '';
  color: string = '';

  constructor(label: string, color: string) {
    this.label = label;
    this.color = color;
  }
}

const BACKGROUND_SWATCHES: BackgroundSwatch[] = [
  new BackgroundSwatch('默认', '#F7F6FA'),
  new BackgroundSwatch('暖纸', '#FFF8ED'),
  new BackgroundSwatch('薄荷', '#EEF7F2'),
  new BackgroundSwatch('浅空', '#EDF4FB'),
  new BackgroundSwatch('樱粉', '#FBF0F4'),
  new BackgroundSwatch('浅灰', '#F2F3F5')
];

@Entry
@Component
struct ScheduleAppearancePage {
  @State appearance: ScheduleAppearance = new ScheduleAppearance();
  @State previewWidth: number = 0;
  @State showCustomSheet: boolean = false;
  @State customSlot: number = 0;

  aboutToAppear(): void {
    this.appearance = ScheduleAppearanceStore.load();
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 1800 });
  }

  private update(mutator: (a: ScheduleAppearance) => void): void {
    const next = ScheduleAppearance.fromJson(this.appearance.toJson());
    mutator(next);
    const previousImage = this.appearance.backgroundImage;
    ScheduleAppearanceStore.save(next, previousImage);
    this.appearance = next;
  }

  private resetAll(): void {
    AlertDialog.show({
      title: '恢复默认外观',
      message: '将恢复经典浅彩配色、默认背景和默认显示设置，已选的背景图片也会移除。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '恢复默认',
        fontColor: AppColor.error,
        action: () => {
          const previousImage = this.appearance.backgroundImage;
          this.appearance = ScheduleAppearanceStore.reset(previousImage);
          this.toast('已恢复默认外观');
        }
      }
    });
  }

  private async pickBackgroundImage(): Promise<void> {
    try {
      const photoPicker = new picker.PhotoViewPicker();
      const options = new picker.PhotoSelectOptions();
      options.MIMEType = picker.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const result = await photoPicker.select(options);
      if (result.photoUris === undefined || result.photoUris.length === 0) {
        return;
      }
      const uri = result.photoUris[0];
      const context = getContext(this) as common.UIAbilityContext;
      const savedPath = ScheduleAppearanceStore.importBackgroundImage(uri, context.filesDir);
      this.update((a: ScheduleAppearance) => {
        a.backgroundImage = savedPath;
        a.lightBackground = '';
      });
      this.toast('已设置课表背景');
    } catch (e) {
      this.toast('选择图片失败，请重试');
    }
  }

  private swatchSelected(item: BackgroundSwatch): boolean {
    if (this.appearance.hasBackgroundImage()) {
      return false;
    }
    const current = this.appearance.lightBackground.length > 0 ? this.appearance.lightBackground : '#F7F6FA';
    return current.toUpperCase() === item.color.toUpperCase();
  }

  private clearCustomSlot(slot: number): void {
    this.update((a: ScheduleAppearance) => {
      const next: Record<string, string> = {};
      for (const key of Object.keys(a.customColors)) {
        if (key !== `${slot}`) {
          next[key] = a.customColors[key];
        }
      }
      a.customColors = next;
    });
    this.showCustomSheet = false;
  }

  private backgroundImageSource(): string {
    try {
      return fileUri.getUriFromPath(this.appearance.backgroundImage);
    } catch (e) {
      return '';
    }
  }

  private previewHeight(): number {
    return 42 + 5 * this.appearance.style.cellHeight + 10;
  }

  private previewColumnWidth(): number {
    const days = this.appearance.visibleWeekdays().length;
    if (this.previewWidth <= 36 || days <= 0) {
      return 40;
    }
    return (this.previewWidth - 34) / days;
  }

  private previewDayVisible(day: number): boolean {
    return this.appearance.visibleWeekdays().indexOf(day) >= 0;
  }

  private previewSampleVisible(sample: PreviewSample): boolean {
    if (!this.previewDayVisible(sample.day)) {
      return false;
    }
    if (sample.nonCurrent && !this.appearance.style.showNonCurrent) {
      return false;
    }
    return true;
  }

  private sampleX(sample: PreviewSample): number {
    const days = this.appearance.visibleWeekdays();
    const index = days.indexOf(sample.day);
    return 34 + index * this.previewColumnWidth() + 2;
  }

  private sampleY(sample: PreviewSample): number {
    return (sample.start - 1) * this.appearance.style.cellHeight + 2;
  }

  private sampleWidth(): number {
    return Math.max(8, this.previewColumnWidth() - 4);
  }

  private sampleHeight(sample: PreviewSample): number {
    return sample.len * this.appearance.style.cellHeight - 4;
  }

  @Builder
  private previewCard() {
    Column({ space: 6 }) {
      Row() {
        Text('实时预览')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
        Blank()
        Text(`${this.appearance.paletteLabel()}${this.appearance.hasBackgroundImage() ? ' · 图片背景' : ''}`)
          .fontSize(11)
          .fontColor(AppColor.textTertiary)
      }
      .width('100%')
      .padding({ left: 4, right: 4 })

      Stack({ alignContent: Alignment.TopStart }) {
        if (this.appearance.hasBackgroundImage()) {
          Image(this.backgroundImageSource())
            .width('100%')
            .height(this.previewHeight())
            .objectFit(ImageFit.Cover)
            .opacity(0.62)
        }

        Column() {
          // 预览表头
          Row() {
            Text('10月')
              .fontSize(9)
              .fontColor(AppColor.textSecondary)
              .width(34)
              .textAlign(TextAlign.Center)
            ForEach(this.appearance.visibleWeekdays(), (day: number) => {
              Column({ space: 1 }) {
                Text(`周${PREVIEW_WEEKDAYS[day - 1]}`)
                  .fontSize(9.5)
                  .fontColor(AppColor.textSecondary)
                Text(`${day + 11}`)
                  .fontSize(8.5)
                  .fontColor(AppColor.textTertiary)
              }
              .layoutWeight(1)
            }, (day: number) => `ph${day}`)
          }
          .width('100%')
          .height(42)
          .alignItems(VerticalAlign.Center)

          Stack({ alignContent: Alignment.TopStart }) {
            // 网格与节次
            Row() {
              Column() {
                ForEach(Array.from({ length: 5 }, (_: Object, i: number) => i + 1), (p: number) => {
                  Column({ space: 0 }) {
                    Text(`${p}`)
                      .fontSize(10)
                      .fontColor(AppColor.textSecondary)
                    if (this.appearance.style.showPeriodTime) {
                      Text(PREVIEW_START[p - 1])
                        .fontSize(7)
                        .fontColor(AppColor.textTertiary)
                    }
                  }
                  .width(34)
                  .height(this.appearance.style.cellHeight)
                  .justifyContent(FlexAlign.Center)
                  .border({
                    width: { bottom: this.appearance.style.showGrid ? 0.5 : 0 },
                    color: 'rgba(0,0,0,0.14)'
                  })
                }, (p: number) => `pp${p}`)
              }
              .width(34)

              ForEach(this.appearance.visibleWeekdays(), (day: number) => {
                Column() {
                  ForEach(Array.from({ length: 5 }, (_: Object, i: number) => i + 1), (p: number) => {
                    Row()
                      .width('100%')
                      .height(this.appearance.style.cellHeight)
                      .border({
                        width: {
                          bottom: this.appearance.style.showGrid ? 0.5 : 0,
                          left: this.appearance.style.showGrid ? 0.5 : 0
                        },
                        color: 'rgba(0,0,0,0.14)'
                      })
                  }, (p: number) => `pcell${day}-${p}`)
                }
                .layoutWeight(1)
              }, (day: number) => `pcol${day}`)
            }
            .width('100%')
            .height(5 * this.appearance.style.cellHeight)

            // 示例课程块
            ForEach(PREVIEW_SAMPLES, (sample: PreviewSample) => {
              if (this.previewSampleVisible(sample)) {
                Column() {
                  if (sample.nonCurrent) {
                    Text('非本周')
                      .fontSize(7)
                      .fontColor(this.appearance.cellColors(sample.slot, true).fg)
                      .maxLines(1)
                  }
                  Text(sample.name)
                    .fontSize(Math.max(9, Math.min(18, this.appearance.style.courseFontSize)))
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.appearance.cellColors(sample.slot, sample.nonCurrent).fg)
                    .maxLines(2)
                    .textAlign(TextAlign.Center)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(sample.room)
                    .fontSize(7.5)
                    .fontColor(this.appearance.cellColors(sample.slot, sample.nonCurrent).fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .padding({ left: 1, right: 1, top: 2, bottom: 2 })
                .width(this.sampleWidth())
                .height(this.sampleHeight(sample))
                .backgroundColor(this.appearance.cellColors(sample.slot, sample.nonCurrent).bg)
                .borderRadius(this.appearance.style.cornerRadius)
                .border({
                  width: 0.8,
                  color: this.appearance.cellColors(sample.slot, sample.nonCurrent).border
                })
                .position({ x: this.sampleX(sample), y: this.sampleY(sample) })
              }
            }, (sample: PreviewSample) => `${sample.slot}-${sample.day}`)
          }
          .width('100%')
          .height(5 * this.appearance.style.cellHeight)
          .onAreaChange((_old: Area, next: Area) => {
            const w = Number(next.width);
            if (!isNaN(w) && w > 0) {
              this.previewWidth = w;
            }
          })
        }
        .width('100%')
      }
      .width('100%')
      .height(this.previewHeight())
      .backgroundColor(this.appearance.canvasColor())
      .borderRadius(16)
      .clip(true)
      .border({ width: 1, color: AppColor.divider })
    }
    .width('100%')
  }

  @Builder
  private sectionTitle(title: string) {
    Text(title)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppColor.textSecondary)
      .width('100%')
      .padding({ left: 4, top: 6, bottom: 2 })
  }

  @Builder
  private toggleRow(title: string, subtitle: string, isOn: boolean, onChange: (value: boolean) => void) {
    Row() {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(14.5)
          .fontColor(AppColor.text)
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(11.5)
            .fontColor(AppColor.textTertiary)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .width(44)
        .height(24)
        .selectedColor(AppColor.seed)
        .onChange((value: boolean) => {
          onChange(value);
        })
    }
    .width('100%')
    .padding({ top: 11, bottom: 11 })
  }

  @Builder
  private sliderRow(title: string, valueText: string, value: number, min: number, max: number, step: number,
    onChange: (value: number) => void) {
    Column({ space: 2 }) {
      Row() {
        Text(title)
          .fontSize(14.5)
          .fontColor(AppColor.text)
        Blank()
        Text(valueText)
          .fontSize(12)
          .fontColor(AppColor.seed)
      }
      .width('100%')

      Slider({ value: value, min: min, max: max, step: step, style: SliderStyle.OutSet })
        .width('100%')
        .selectedColor(AppColor.seed)
        .trackColor(AppColor.surfaceVariant)
        .onChange((changed: number) => {
          onChange(changed);
        })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
  }

  @Builder
  private paletteRow(option: SchedulePaletteOption) {
    Row({ space: 12 }) {
      Row({ space: 5 }) {
        ForEach(option.colors.slice(0, 4), (color: string) => {
          Row()
            .width(22)
            .height(30)
            .backgroundColor(color)
            .borderRadius(7)
        }, (color: string, index: number) => `ps-${option.id}-${index}`)
      }

      Text(option.label)
        .fontSize(15)
        .fontWeight(this.appearance.palette === option.id ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(AppColor.text)
        .layoutWeight(1)

      if (this.appearance.palette === option.id) {
        Text('✓')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.seed)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    .backgroundColor(this.appearance.palette === option.id ? AppColor.brandLight : AppColor.surfaceVariant)
    .borderRadius(14)
    .border({
      width: this.appearance.palette === option.id ? 1.5 : 0,
      color: this.appearance.palette === option.id ? AppColor.seed : Color.Transparent
    })
    .onClick(() => {
      this.update((a: ScheduleAppearance) => {
        a.palette = option.id;
      });
    })
  }

  @Builder
  private backgroundSwatches() {
    Row({ space: 10 }) {
      ForEach(BACKGROUND_SWATCHES, (item: BackgroundSwatch) => {
        Column({ space: 5 }) {
          Stack() {
            if (this.swatchSelected(item)) {
              Text('✓')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.seed)
            }
          }
          .width(38)
          .height(38)
          .backgroundColor(item.color)
          .borderRadius(12)
          .border({
            width: this.swatchSelected(item) ? 1.5 : 1,
            color: this.swatchSelected(item) ? AppColor.seed : AppColor.divider
          })

          Text(item.label)
            .fontSize(11)
            .fontColor(AppColor.textSecondary)
        }
        .onClick(() => {
          this.update((a: ScheduleAppearance) => {
            a.lightBackground = item.color === '#F7F6FA' ? '' : item.color;
            a.backgroundImage = '';
          });
        })
      }, (item: BackgroundSwatch) => item.label)
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceBetween)
  }

  @Builder
  private customColorSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.32)')
        .onClick(() => {
          this.showCustomSheet = false;
        })

      Column({ space: 14 }) {
        Row() {
          Text(`第 ${this.customSlot + 1} 种课程颜色`)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
          Blank()
          Text('关闭')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .onClick(() => {
              this.showCustomSheet = false;
            })
        }
        .width('100%')

        Text('选择后只影响该课程颜色槽位，切换配色预设不会改变自定义颜色。')
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(SCHEDULE_CUSTOM_COLORS, (color: string) => {
            Stack() {
              if (this.appearance.slotBackground(this.customSlot).toUpperCase() === color.toUpperCase() &&
                this.appearance.customColors[`${this.customSlot}`] !== undefined) {
                Text('✓')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColor.text)
              }
            }
            .width(42)
            .height(42)
            .margin({ right: 10, bottom: 10 })
            .backgroundColor(color)
            .borderRadius(12)
            .border({ width: 1, color: AppColor.divider })
            .onClick(() => {
              this.update((a: ScheduleAppearance) => {
                a.customColors[`${this.customSlot}`] = color.toUpperCase();
              });
              this.showCustomSheet = false;
            })
          }, (color: string) => color)
        }
        .width('100%')

        Button('跟随当前配色预设')
          .fontSize(14)
          .fontColor(AppColor.seed)
          .backgroundColor(AppColor.brandLight)
          .width('100%')
          .height(44)
          .onClick(() => {
            this.clearCustomSlot(this.customSlot);
          })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(AppColor.card)
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        // 顶部栏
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
          Text('课表外观')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
            .layoutWeight(1)
            .padding({ left: 4 })
          Text('重置')
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => {
              this.resetAll();
            })
        }
        .width('100%')
        .padding({ left: 8, right: 12, top: 8, bottom: 4 })

        Scroll() {
          Column({ space: 10 }) {
            this.previewCard()

            this.sectionTitle('配色预设')
            Column({ space: 8 }) {
              ForEach(SCHEDULE_PALETTES, (option: SchedulePaletteOption) => {
                this.paletteRow(option)
              }, (option: SchedulePaletteOption) => option.id)
            }
            .width('100%')

            this.sectionTitle('自定义配色')
            Column({ space: 10 }) {
              Text('点选一个课程颜色槽位，可单独更换颜色或恢复预设。')
                .fontSize(12)
                .fontColor(AppColor.textTertiary)
                .width('100%')
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(Array.from({ length: 15 }, (_: Object, i: number) => i), (slot: number) => {
                    Stack() {
                      Text(`${slot + 1}`)
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.appearance.cellColors(slot, false).fg)
                      if (this.appearance.customColors[`${slot}`] !== undefined) {
                        Row()
                          .width(7)
                          .height(7)
                          .borderRadius(4)
                          .backgroundColor(AppColor.seed)
                          .position({ x: 28, y: 4 })
                      }
                    }
                    .width(42)
                    .height(42)
                    .backgroundColor(this.appearance.slotBackground(slot))
                    .borderRadius(12)
                    .border({ width: 1, color: AppColor.divider })
                    .onClick(() => {
                      this.customSlot = slot;
                      this.showCustomSheet = true;
                    })
                  }, (slot: number) => `slot-${slot}`)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColor.card)
            .borderRadius(AppSize.cardRadius)

            this.sectionTitle('课表背景')
            Column({ space: 12 }) {
              this.backgroundSwatches()
              Row({ space: 10 }) {
                Button('从相册选择图片')
                  .fontSize(13)
                  .height(36)
                  .fontColor(AppColor.seed)
                  .backgroundColor(AppColor.brandLight)
                  .onClick(() => {
                    this.pickBackgroundImage();
                  })
                if (this.appearance.hasBackgroundImage() || this.appearance.lightBackground.length > 0) {
                  Button('恢复默认背景')
                    .fontSize(13)
                    .height(36)
                    .fontColor(AppColor.textSecondary)
                    .backgroundColor(AppColor.surfaceVariant)
                    .onClick(() => {
                      this.update((a: ScheduleAppearance) => {
                        a.backgroundImage = '';
                        a.lightBackground = '';
                      });
                    })
                }
              }
              .width('100%')
            }
            .width('100%')
            .padding(14)
            .backgroundColor(AppColor.card)
            .borderRadius(AppSize.cardRadius)

            this.sectionTitle('显示设置')
            Column() {
              this.toggleRow('显示网格线', '显示课表单元格的浅色分隔线', this.appearance.style.showGrid,
                (value: boolean) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.showGrid = value;
                  });
                })
              Divider().color(AppColor.divider)
              this.toggleRow('显示节次时间', '在左侧节次下方显示上课时间', this.appearance.style.showPeriodTime,
                (value: boolean) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.showPeriodTime = value;
                  });
                })
              Divider().color(AppColor.divider)
              this.toggleRow('显示周六', '关闭后课表只显示周一到周五', this.appearance.style.showSaturday,
                (value: boolean) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.showSaturday = value;
                  });
                })
              Divider().color(AppColor.divider)
              this.toggleRow('显示周日', '关闭后课表不显示周日列', this.appearance.style.showSunday,
                (value: boolean) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.showSunday = value;
                  });
                })
              Divider().color(AppColor.divider)
              this.toggleRow('显示非本周课程', '以灰色显示当前周不上、但其他周会上的课程', this.appearance.style.showNonCurrent,
                (value: boolean) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.showNonCurrent = value;
                  });
                })
              Divider().color(AppColor.divider)
              this.toggleRow('边框跟随课程颜色', '关闭后课程卡片统一使用浅灰边框', this.appearance.style.borderUsesCourseColor,
                (value: boolean) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.borderUsesCourseColor = value;
                  });
                })
              Divider().color(AppColor.divider)
              this.sliderRow('每节课高度', `${Math.round(this.appearance.style.cellHeight)}`, this.appearance.style.cellHeight,
                40, 100, 2, (value: number) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.cellHeight = Math.round(value);
                  });
                })
              Divider().color(AppColor.divider)
              this.sliderRow('课程卡片圆角', `${Math.round(this.appearance.style.cornerRadius)}`, this.appearance.style.cornerRadius,
                0, 20, 1, (value: number) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.cornerRadius = Math.round(value);
                  });
                })
              Divider().color(AppColor.divider)
              this.sliderRow('课程字号', `${this.appearance.style.courseFontSize.toFixed(1)}`, this.appearance.style.courseFontSize,
                9, 18, 0.5, (value: number) => {
                  this.update((a: ScheduleAppearance) => {
                    a.style.courseFontSize = Math.round(value * 2) / 2;
                  });
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 2, bottom: 4 })
            .backgroundColor(AppColor.card)
            .borderRadius(AppSize.cardRadius)

            Text('设置会立即保存，并同步到课表页面。')
              .fontSize(11)
              .fontColor(AppColor.textTertiary)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 8, bottom: 4 })

            Blank().height(90)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')

      if (this.showCustomSheet) {
        this.customColorSheet()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}