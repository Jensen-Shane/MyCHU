interface WeekCourse {
  start: string;
  period: string;
  name: string;
  place: string;
  bg: string;
  accent: string;
}

interface WeekDay {
  label: string;
  isToday: boolean;
  more: number;
  entries: WeekCourse[];
}

interface WeekPayload {
  kind: string;
  state: string;
  week: number;
  total: number;
  todayIndex: number;
  summary: string;
  emptyTitle: string;
  emptySub: string;
  days: WeekDay[];
}

const EMPTY_WEEK: WeekPayload = {
  kind: 'week',
  state: 'none',
  week: 0,
  total: 0,
  todayIndex: 0,
  summary: '',
  emptyTitle: '还没有课表',
  emptySub: '打开 MyCHU 登录并同步教务课表',
  days: []
};

let weekCardStorage = new LocalStorage();

@Entry(weekCardStorage)
@Component
struct WeeklyScheduleCard {
  @LocalStorageProp('payload') payload: string = '';

  private model(): WeekPayload {
    if (this.payload.length === 0) {
      return EMPTY_WEEK;
    }
    try {
      return JSON.parse(this.payload) as WeekPayload;
    } catch (e) {
      return EMPTY_WEEK;
    }
  }

  @Builder
  courseChip(c: WeekCourse, maxLines: number) {
    Column() {
      Text(c.period)
        .fontSize(7)
        .fontWeight(FontWeight.Medium)
        .fontColor(c.accent)
        .maxLines(1)
        .lineHeight(9)
      Text(c.name)
        .fontSize(9)
        .fontWeight(FontWeight.Medium)
        .fontColor('#1A1C1E')
        .maxLines(maxLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .lineHeight(11.5)
        .margin({ top: 1 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 2, right: 2, top: 3, bottom: 3 })
    .backgroundColor(c.bg)
    .borderRadius(6)
    .margin({ bottom: 3 })
  }

  build() {
    Column() {
        Row() {
          Row({ space: 6 }) {
            Text('C')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .textAlign(TextAlign.Center)
              .width(20)
              .height(20)
              .backgroundColor('#0A5CAD')
              .borderRadius(6)
            Text('本周课表')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor('#0A5CAD')
            if (this.model().week > 0) {
              Text(`第${this.model().week}周`)
                .fontSize(9.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#0A5CAD')
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor('#DCEAFF')
                .borderRadius(8)
                .margin({ left: 2 })
            }
          }
          .alignItems(VerticalAlign.Center)

          Blank()

          Text(this.model().summary.length > 0 ? this.model().summary : 'MyCHU')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#5F6368')
            .maxLines(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.model().state === 'ok') {
          Row({ space: 3 }) {
            ForEach(this.model().days, (day: WeekDay, dayIndex: number) => {
              Column() {
                Text(day.label)
                  .fontSize(9.5)
                  .fontWeight(day.isToday ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(day.isToday ? '#FFFFFF' : '#5F6368')
                  .textAlign(TextAlign.Center)
                  .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                  .backgroundColor(day.isToday ? '#0A5CAD' : Color.Transparent)
                  .borderRadius(7)
                  .margin({ bottom: 4 })

                if (day.entries.length === 0) {
                  Text('—')
                    .fontSize(9)
                    .fontColor('#C5CAD3')
                    .margin({ top: 8 })
                } else {
                  ForEach(day.entries, (c: WeekCourse, courseIndex: number) => {
                    this.courseChip(c, day.entries.length <= 3 ? 3 : 2)
                  }, (c: WeekCourse, courseIndex: number) => `${dayIndex}_${courseIndex}_${c.name}_${c.period}`)
                  if (day.more > 0) {
                    Text(`+${day.more}`)
                      .fontSize(8)
                      .fontColor('#8A9099')
                      .margin({ top: 1 })
                  }
                }
              }
              .width(0)
              .layoutWeight(1)
              .height('100%')
              .alignItems(HorizontalAlign.Center)
              .padding({ left: 2, right: 2, top: 3, bottom: 3 })
              .backgroundColor(day.isToday ? '#EAF2FF' : Color.Transparent)
              .borderRadius(10)
            }, (day: WeekDay, dayIndex: number) => `${dayIndex}_${day.label}_${day.isToday}_${day.entries.length}_${day.more}`)
          }
          .width('100%')
          .layoutWeight(1)
          .margin({ top: 6 })
          .alignItems(VerticalAlign.Top)
        } else {
          Column({ space: 4 }) {
            Text(this.model().emptyTitle)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#1A1C1E')
              .maxLines(1)
            Text(this.model().emptySub)
              .fontSize(10.5)
              .fontColor('#5F6368')
              .textAlign(TextAlign.Center)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 12, right: 12, top: 11, bottom: 10 })
      .backgroundColor('#F6F9FF')
      .onClick(() => {
        postCardAction(this, {
          action: 'router',
          abilityName: 'EntryAbility',
          params: { 'from': 'weekly_schedule' }
        });
      })
  }
}