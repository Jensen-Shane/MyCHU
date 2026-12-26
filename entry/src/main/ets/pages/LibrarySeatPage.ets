import { promptAction, router } from '@kit.ArkUI';
import { AppColor } from '../common/Theme';
import { ChaoxingService, ChaoxingSessionInfo } from '../services/ChaoxingService';

interface SeatEntry {
  key: string;
  title: string;
  subtitle: string;
  detail: string;
  url: string;
  badge: string;
  tint: string;
}

const SEAT_ENTRIES: SeatEntry[] = [
  {
    key: 'short',
    title: '短约',
    subtitle: '图书馆短约座位预约',
    detail: '适合当天或短时段选座，使用学习通账号直接进入超星座位预约页。',
    url: 'https://reserve.chaoxing.com/front/apps/seatengine/index?seatId=4306',
    badge: '短',
    tint: '#1F8A70'
  },
  {
    key: 'long',
    title: '长约',
    subtitle: '图书馆长约座位预约',
    detail: '适合长期固定座位预约，使用学习通账号直接进入超星座位预约页。',
    url: 'https://reserve.chaoxing.com/front/apps/seatengine/index?seatId=4314',
    badge: '长',
    tint: '#B08968'
  }
];

/**
 * 图书馆预约：对应原版 LibrarySeatApp 的「短约 / 长约」入口组。
 * 两种预约都通过 ChaoxingWebPage（已保存学习通会话播种 Cookie）打开超星座位预约页；
 * 未登录学习通时给出引导，登录返回后自动刷新状态。
 */
@Entry
@Component
struct LibrarySeatPage {
  @State loggedIn: boolean = false;
  @State userName: string = '';

  aboutToAppear(): void {
    this.refresh();
  }

  onPageShow(): void {
    this.refresh();
  }

  private refresh(): void {
    const info: ChaoxingSessionInfo | null = ChaoxingService.sessionInfo();
    this.loggedIn = info !== null;
    this.userName = info !== null ? info.displayName : '';
  }

  private openLogin(): void {
    router.pushUrl({ url: 'pages/ChaoxingLoginPage' });
  }

  private openSeat(entry: SeatEntry): void {
    this.refresh();
    if (!this.loggedIn) {
      promptAction.showToast({ message: '请先登录学习通账号' });
      this.openLogin();
      return;
    }
    const seeded = ChaoxingService.seedWebCookies();
    if (seeded === 0) {
      promptAction.showToast({ message: '学习通会话已失效，请重新登录' });
      this.openLogin();
      return;
    }
    router.pushUrl({
      url: 'pages/ChaoxingWebPage',
      params: { title: `图书馆${entry.title}`, url: entry.url }
    });
  }

  @Builder
  private headerBar() {
    Row() {
      Text('‹')
        .fontSize(30)
        .fontColor(AppColor.text)
        .width(36)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          router.back();
        })
      Text('图书馆预约')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('刷新')
        .fontSize(14)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .onClick(() => {
          this.refresh();
          promptAction.showToast({ message: this.loggedIn ? '已连接学习通账号' : '尚未登录学习通' });
        })
    }
    .width('100%')
    .padding({ left: 6, right: 12, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private accountCard() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Text(this.loggedIn ? '✓' : '!')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width(28)
          .height(28)
          .textAlign(TextAlign.Center)
          .borderRadius(14)
          .backgroundColor(this.loggedIn ? '#2E9E6B' : AppColor.warning)
        Column({ space: 3 }) {
          Text(this.loggedIn ? '已登录学习通' : '尚未登录学习通')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
          Text(this.loggedIn
            ? `${this.userName.length > 0 ? this.userName : '已保存账号'} · 可直接进入短约或长约`
            : '图书馆座位预约使用学习通账号，需要先完成一次学习通登录')
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
            .lineHeight(18)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      if (!this.loggedIn) {
        Button('去登录学习通')
          .fontSize(14)
          .height(38)
          .width('100%')
          .backgroundColor(AppColor.seed)
          .fontColor(Color.White)
          .onClick(() => {
            this.openLogin();
          })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }

  @Builder
  private seatCard(entry: SeatEntry) {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text(entry.badge)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width(46)
          .height(46)
          .textAlign(TextAlign.Center)
          .borderRadius(14)
          .backgroundColor(entry.tint)
        Column({ space: 4 }) {
          Text(`图书馆${entry.title}`)
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
          Text(entry.subtitle)
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('›')
          .fontSize(26)
          .fontColor(AppColor.textSecondary)
      }
      .width('100%')

      Text(entry.detail)
        .fontSize(13)
        .fontColor(AppColor.textSecondary)
        .lineHeight(20)
        .width('100%')

      Button(this.loggedIn ? `进入图书馆${entry.title}` : '登录学习通后使用')
        .fontSize(14)
        .height(38)
        .width('100%')
        .backgroundColor(this.loggedIn ? entry.tint : AppColor.brandLight)
        .fontColor(this.loggedIn ? Color.White : AppColor.seed)
        .onClick(() => {
          this.openSeat(entry);
        })
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
    .onClick(() => {
      this.openSeat(entry);
    })
  }

  build() {
    Column() {
      this.headerBar()
      Scroll() {
        Column({ space: 14 }) {
          this.accountCard()
          ForEach(SEAT_ENTRIES, (entry: SeatEntry) => {
            this.seatCard(entry)
          }, (entry: SeatEntry) => entry.key)
          Text('座位预约结果与签到以超星座位预约页面为准。')
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 4, bottom: 18 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}