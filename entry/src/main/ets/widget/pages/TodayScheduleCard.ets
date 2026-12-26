interface TodayCourse {
  start: string;
  period: string;
  name: string;
  place: string;
  bg: string;
  accent: string;
}

interface TodayPayload {
  kind: string;
  state: string;
  dateLine: string;
  week: number;
  total: number;
  summary: string;
  emptyTitle: string;
  emptySub: string;
  courses: TodayCourse[];
}

const EMPTY_TODAY: TodayPayload = {
  kind: 'today',
  state: 'none',
  dateLine: '',
  week: 0,
  total: 0,
  summary: '',
  emptyTitle: '还没有课表',
  emptySub: '打开 MyCHU 登录并同步教务课表',
  courses: []
};

let todayCardStorage = new LocalStorage();

@Entry(todayCardStorage)
@Component
struct TodayScheduleCard {
  @LocalStorageProp('payload') payload: string = '';

  private model(): TodayPayload {
    if (this.payload.length === 0) {
      return EMPTY_TODAY;
    }
    try {
      return JSON.parse(this.payload) as TodayPayload;
    } catch (e) {
      return EMPTY_TODAY;
    }
  }

  @Builder
  courseCard(c: TodayCourse) {
    Column() {
      Row({ space: 4 }) {
        Text(c.start.length > 0 ? c.start : c.period)
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(c.accent)
          .maxLines(1)
        if (c.start.length > 0) {
          Text(`· ${c.period}`)
            .fontSize(9)
            .fontColor('#5F6368')
            .maxLines(1)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(c.name)
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor('#1A1C1E')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .lineHeight(16)
        .margin({ top: 3 })

      Blank()

      Text(c.place.length > 0 ? c.place : '地点待定')
        .fontSize(9)
        .fontColor('#5F6368')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width(0)
    .layoutWeight(1)
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 8, right: 8, top: 7, bottom: 7 })
    .backgroundColor(c.bg)
    .borderRadius(12)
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
            Text('今日课表')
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

          Column({ space: 1 }) {
            Text(this.model().dateLine)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#5F6368')
              .maxLines(1)
            if (this.model().summary.length > 0) {
              Text(this.model().summary)
                .fontSize(9)
                .fontColor('#8A9099')
                .maxLines(1)
            }
          }
          .alignItems(HorizontalAlign.End)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (this.model().state === 'ok') {
          Row({ space: 8 }) {
            ForEach(this.model().courses, (c: TodayCourse, index: number) => {
              this.courseCard(c)
            }, (c: TodayCourse, index: number) => `${index}_${c.name}_${c.start}_${c.place}`)
          }
          .width('100%')
          .layoutWeight(1)
          .margin({ top: 8 })
        } else {
          Column({ space: 4 }) {
            Text(this.model().emptyTitle)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#1A1C1E')
              .maxLines(1)
            Text(this.model().emptySub)
              .fontSize(10)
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
      .padding({ left: 12, right: 12, top: 10, bottom: 11 })
      .backgroundColor('#F6F9FF')
      .onClick(() => {
        postCardAction(this, {
          action: 'router',
          abilityName: 'EntryAbility',
          params: { 'from': 'today_schedule' }
        });
      })
  }
}