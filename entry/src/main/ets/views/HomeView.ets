import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { AppSymbolTile } from '../common/AppSymbolTile';
import { AppLauncher } from '../common/AppLauncher';
import { WeatherNow, WeatherService } from '../services/WeatherService';
import { AuthService } from '../services/AuthService';
import { Catalog, AppItem } from '../model/Catalog';
import { PersonalizationStore } from '../services/PersonalizationStore';
import { PersonalSchedule, ScheduleEntry, cleanScheduleLocation } from '../model/Schedule';
import { CalendarDateUtil } from '../model/Calendar';
import { ScheduleStore } from '../services/ScheduleStore';
import { PortalNotice } from '../model/Notice';
import { NoticeStore } from '../services/NoticeStore';

@Component
export struct HomeView {
  @Prop isLoggedIn: boolean = false;
  @StorageLink('mainTab') mainTab: number = 0;
  @StorageLink('scheduleRevision') @Watch('onScheduleChanged') scheduleRevision: number = 0;
  @StorageLink('homeShortcutsRevision') @Watch('onShortcutsChanged') shortcutsRevision: number = 0;
  @State shortcuts: string[] = [];
  @State weather: WeatherNow | null = null;
  @State dateText: string = '';
  @State greeting: string = '';
  @State schedule: PersonalSchedule | null = null;
  @State viewWeek: number = 1;
  @State todayEntries: ScheduleEntry[] = [];
  @State notices: PortalNotice[] = [];
  @State noticeRevision: number = 0;
  @StorageLink('noticeRevision') @Watch('onNoticeChanged') cachedNoticeRevision: number = 0;
  private todayWeekday: number = 1;

  aboutToAppear(): void {
    const now = new Date();
    const weekdays: string[] = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];
    this.dateText = `${now.getMonth() + 1}月${now.getDate()}日 ${weekdays[now.getDay()]}`;
    const hour = now.getHours();
    if (hour < 6) {
      this.greeting = '夜深了';
    } else if (hour < 11) {
      this.greeting = '上午好';
    } else if (hour < 14) {
      this.greeting = '中午好';
    } else if (hour < 18) {
      this.greeting = '下午好';
    } else {
      this.greeting = '晚上好';
    }
    const cached = WeatherService.peek();
    if (cached !== null) {
      this.weather = cached;
    }
    WeatherService.fetch().then((w: WeatherNow | null) => {
      if (w !== null) {
        this.weather = w;
      }
    });
    this.todayWeekday = now.getDay() === 0 ? 7 : now.getDay();
    this.shortcuts = PersonalizationStore.loadShortcuts();
    this.reloadSchedule();
    this.reloadNotices();
  }

  onShortcutsChanged(): void {
    this.shortcuts = PersonalizationStore.loadShortcuts();
  }

  onNoticeChanged(): void {
    this.reloadNotices();
  }

  onScheduleChanged(): void {
    this.reloadSchedule();
  }

  private reloadNotices(): void {
    const cached = NoticeStore.loadFirstPage();
    const top: PortalNotice[] = [];
    for (const n of cached) {
      if (top.length >= 3) {
        break;
      }
      top.push(n);
    }
    this.notices = top;
    this.noticeRevision++;
  }

  private reloadSchedule(): void {
    const s = ScheduleStore.loadSchedule();
    this.schedule = s;
    if (s === null) {
      this.todayEntries = [];
      return;
    }
    let week = ScheduleStore.getSelectedWeek();
    if (ScheduleStore.getManualWeekDay() !== CalendarDateUtil.todayKey()) {
      const auto = ScheduleStore.currentTeachingWeekFor(s);
      if (auto > 0) {
        week = auto;
        ScheduleStore.setSelectedWeek(auto);
      }
    }
    this.viewWeek = week < 1 || week > s.maxWeek ? 1 : week;
    const list: ScheduleEntry[] = [];
    for (const e of s.entries) {
      if (e.weekday === this.todayWeekday && e.isVisibleInWeek(this.viewWeek)) {
        list.push(e);
      }
    }
    list.sort((a: ScheduleEntry, b: ScheduleEntry) => a.startPeriod - b.startPeriod);
    this.todayEntries = list;
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 1800 });
  }

  private coreShortcuts(): AppItem[] {
    const all = Catalog.all();
    const out: AppItem[] = [];
    for (const id of this.shortcuts) {
      for (const item of all) {
        if (item.id === id && item.ready) {
          out.push(item);
          break;
        }
      }
    }
    return out;
  }

  build() {
    Scroll() {
      Column({ space: AppSize.gap }) {
        // 顶部问候 + 天气
        Row() {
          Column({ space: 2 }) {
            Text(this.isLoggedIn ? `${this.greeting}，${AuthService.displayName()}` : `${this.greeting}，长大同学`)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
            Text(`${this.dateText} · 渭水校区`)
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.weather !== null) {
            Row({ space: 6 }) {
              Text(this.weather.icon).fontSize(18)
              Column({ space: 0 }) {
                Text(`${this.weather.temperature}°`)
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColor.text)
                Text(this.weather.text)
                  .fontSize(10)
                  .fontColor(AppColor.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
            }
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(AppColor.card)
            .borderRadius(20)
          }
        }
        .width('100%')
        .padding({ top: 12 })

        // 教学周 / 今日课表卡片
        Column({ space: 10 }) {
          Row() {
            Text('课表')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.seed)
            Blank()
            Text(this.schedule !== null ? `第${this.viewWeek}周 · 今日 ${this.todayEntries.length} 节` : '教学周待同步')
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
          }
          .width('100%')

          if (this.schedule !== null) {
            if (this.todayEntries.length === 0) {
              Text('今天没有课')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
              Text(`${this.schedule.semesterLabel.length > 0 ? this.schedule.semesterLabel : '本学期'} · 第${this.viewWeek}周`)
                .fontSize(13)
                .fontColor(AppColor.textSecondary)
            } else {
              ForEach(this.todayEntries.slice(0, 3), (entry: ScheduleEntry) => {
                Row({ space: 10 }) {
                  Text(`${entry.startPeriod}-${entry.endPeriod}节`)
                    .fontSize(11)
                    .fontColor(AppColor.seed)
                    .width(48)
                  Column({ space: 1 }) {
                    Text(entry.displayName())
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(AppColor.text)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(entry.location.length > 0 ? `@${cleanScheduleLocation(entry.location)}` : (entry.teacher.length > 0 ? entry.teacher : ''))
                      .fontSize(11)
                      .fontColor(AppColor.textSecondary)
                      .maxLines(1)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
              }, (entry: ScheduleEntry) => `${entry.sourceId}|${entry.courseName}|${entry.teacher}|${entry.location}|${entry.weekday}|${entry.startPeriod}|${entry.endPeriod}|${entry.weeksText}|${entry.weeks.join(',')}`)
              if (this.todayEntries.length > 3) {
                Text(`还有 ${this.todayEntries.length - 3} 条课程…`)
                  .fontSize(11)
                  .fontColor(AppColor.textTertiary)
              }
            }
          } else if (this.isLoggedIn) {
            Text('还没有导入课表')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
            Text('进入「课表」页即可一键从教务系统导入本学期课表。')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .lineHeight(19)
          } else {
            Text('尚未登录统一身份认证')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
            Text('登录后可同步课表、成绩、考试与空教室。')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
          }

          Row() {
            Button('查看课表')
              .fontSize(13)
              .height(34)
              .backgroundColor(AppColor.seed)
              .onClick(() => {
                const scheduleTabIndex = PersonalizationStore.visibleTabIndex('schedule');
                if (scheduleTabIndex >= 0) {
                  this.mainTab = scheduleTabIndex;
                } else {
                  this.toast('课表页签已隐藏，可在「我的 → 界面自定义」中重新开启');
                }
              })
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .backgroundColor(AppColor.card)
        .borderRadius(AppSize.cardRadius)

        // 天气详情
        if (this.weather !== null) {
          Row() {
            Column({ space: 4 }) {
              Text(`${this.weather.icon} ${this.weather.text}`)
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
              Text(`体感 ${this.weather.apparent}° · 湿度 ${this.weather.humidity}% · 风速 ${this.weather.windSpeed} km/h`)
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Column({ space: 2 }) {
              Text(`最高 ${this.weather.high}°`)
                .fontSize(13)
                .fontColor(AppColor.warning)
              Text(`最低 ${this.weather.low}°`)
                .fontSize(13)
                .fontColor(AppColor.seed)
            }
            .alignItems(HorizontalAlign.End)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)
        }

        // 核心快捷入口（可在「我的 → 界面自定义」中增删与排序）
        if (this.coreShortcuts().length > 0) {
          Column({ space: 12 }) {
            Row() {
              Text('常用功能')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.text)
              Blank()
              Text('自定义 ›')
                .fontSize(12)
                .fontColor(AppColor.seed)
                .padding({ top: 4, bottom: 4, left: 8 })
                .onClick(() => {
                  router.pushUrl({ url: 'pages/PersonalizePage' });
                })
            }
            .width('100%')
            Row() {
              ForEach(this.coreShortcuts(), (item: AppItem) => {
                Column({ space: 7 }) {
                  AppSymbolTile({ appId: item.id, tileSize: 48 })
                  Text(item.name)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppColor.textSecondary)
                    .textAlign(TextAlign.Center)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('20%')
                .alignItems(HorizontalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                .onClick(() => {
                  if (!AppLauncher.open(item.id)) {
                    this.toast(`${item.name}正在迁移中`);
                  }
                })
              }, (item: AppItem) => item.id)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)
        }

        // 通知公告（最近一次打开通知公告页后的首页 3 条缓存预览）
        Column({ space: 6 }) {
          Row() {
            Text('通知公告')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
            Blank()
            Text(this.notices.length > 0 ? '查看全部 ›' : '去看看 ›')
              .fontSize(12)
              .fontColor(AppColor.seed)
              .padding({ top: 4, bottom: 4, left: 8 })
          }
          .width('100%')
          .onClick(() => {
            router.pushUrl({ url: 'pages/NoticePage' });
          })

          if (this.notices.length > 0) {
            ForEach(this.notices, (notice: PortalNotice, index: number) => {
              Row({ space: 10 }) {
                Text(notice.pinned ? '顶' : (notice.read ? '阅' : '告'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(notice.read ? AppColor.textTertiary : AppColor.seed)
                  .width(30)
                  .height(30)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(notice.read ? AppColor.surfaceVariant : AppColor.brandLight)
                  .borderRadius(10)
                Column({ space: 2 }) {
                  Text(notice.title)
                    .fontSize(14)
                    .fontWeight(notice.pinned ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(AppColor.text)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .lineHeight(20)
                  Text(`${notice.column.length > 0 ? notice.column : notice.department} · ${notice.publishedAt}`)
                    .fontSize(11)
                    .fontColor(AppColor.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Text('›')
                  .fontSize(18)
                  .fontColor(AppColor.textTertiary)
              }
              .width('100%')
              .padding({ top: 6, bottom: 6 })
              .onClick(() => {
                router.pushUrl({ url: 'pages/NoticePage' });
              })

              if (index !== this.notices.length - 1) {
                Divider()
                  .color(AppColor.divider)
                  .strokeWidth(1)
              }
            }, (notice: PortalNotice, index: number) => `${this.noticeRevision}|${notice.id}|${notice.read}|${index}`)
          } else {
            Text('查看最新校园通知与公告，了解教务、科研与校园活动安排。')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .lineHeight(19)
              .width('100%')
              .onClick(() => {
                router.pushUrl({ url: 'pages/NoticePage' });
              })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .backgroundColor(AppColor.card)
        .borderRadius(AppSize.cardRadius)

        Blank().height(112)
      }
      .width('100%')
      .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}