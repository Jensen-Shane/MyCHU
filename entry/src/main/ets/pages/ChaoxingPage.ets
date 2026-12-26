import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import {
  ChaoxingException,
  ChaoxingFailure,
  ChaoxingItem,
  ChaoxingPageData,
  ChaoxingSection,
  ChaoxingService,
  formatChaoxingTime,
  needsChaoxingAction
} from '../services/ChaoxingService';

const SECTION_ORDER: ChaoxingSection[] = [
  ChaoxingSection.Courses,
  ChaoxingSection.Assignments,
  ChaoxingSection.Exams,
  ChaoxingSection.Notices
];

function sectionLabel(section: ChaoxingSection): string {
  switch (section) {
    case ChaoxingSection.Courses:
      return '课程';
    case ChaoxingSection.Assignments:
      return '作业';
    case ChaoxingSection.Exams:
      return '考试';
    case ChaoxingSection.Notices:
      return '通知';
    default:
      return '';
  }
}

function emptyMessage(section: ChaoxingSection): string {
  switch (section) {
    case ChaoxingSection.Courses:
      return '暂无学习通课程';
    case ChaoxingSection.Assignments:
      return '暂无学习通作业';
    case ChaoxingSection.Exams:
      return '暂无学习通考试';
    case ChaoxingSection.Notices:
      return '暂无学习通通知';
    default:
      return '暂无内容';
  }
}

/**
 * 学习通：独立账号（官方网页登录），原生读取课程、作业、考试、通知。
 * 对齐原版 ChaoxingPage：四段切换、未读/待处理徽标、通知分页加载、离线缓存与设置。
 */
@Entry
@Component
struct ChaoxingPage {
  @State signedIn: boolean = false;
  @State accountLabel: string = '';
  @State section: ChaoxingSection = ChaoxingSection.Courses;
  @State data: ChaoxingPageData | null = null;
  @State loading: boolean = true;
  @State loadingMore: boolean = false;
  @State errorMessage: string = '';
  @State errorKind: string = '';
  @State fromCache: boolean = false;
  private sessionUid: string = '';
  private appeared: boolean = false;
  private generation: number = 0;

  aboutToAppear(): void {
    this.syncSession(true);
  }

  onPageShow(): void {
    if (!this.appeared) {
      this.appeared = true;
      return;
    }
    this.syncSession(true);
  }

  private syncSession(allowLoad: boolean): void {
    ChaoxingService.initialize();
    const info = ChaoxingService.sessionInfo();
    const uid = info !== null ? info.uid : '';
    if (uid !== this.sessionUid) {
      this.sessionUid = uid;
      this.signedIn = uid.length > 0;
      if (info !== null) {
        this.accountLabel = info.displayName.length > 0 ? info.displayName : `UID ${info.uid}`;
      } else {
        this.accountLabel = '';
      }
      this.data = null;
      this.errorMessage = '';
      this.errorKind = '';
      this.fromCache = false;
      this.loadingMore = false;
      this.generation++;
      if (uid.length > 0 && allowLoad) {
        this.load(true, false);
      } else if (uid.length === 0) {
        this.loading = false;
      }
    } else if (!allowLoad) {
      return;
    }
  }

  private confirmLogin(): void {
    AlertDialog.show({
      title: '登录学习通',
      message: '将在超星官方网页完成登录。MyCHU 只在本机保存维持登录所需的会话，用于读取课程、作业、考试与通知，不保存账号密码，也不上传学业数据。',
      autoCancel: false,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '同意并继续',
        action: () => {
          router.pushUrl({ url: 'pages/ChaoxingLoginPage' });
        }
      }
    });
  }

  private openWeb(title: string, targetUrl: string): void {
    if (targetUrl.length === 0) {
      promptAction.showToast({ message: '页面地址无效' });
      return;
    }
    router.pushUrl({
      url: 'pages/ChaoxingWebPage',
      params: { title: title, url: targetUrl }
    });
  }

  private openItem(item: ChaoxingItem): void {
    if (this.section === ChaoxingSection.Notices) {
      router.pushUrl({
        url: 'pages/ChaoxingNoticeDetailPage',
        params: { id: item.id, title: item.title }
      });
      return;
    }
    this.openWeb(item.title, item.url.length > 0 ? item.url : item.canonicalUrl);
  }

  private async load(force: boolean, more: boolean): Promise<void> {
    if (!this.signedIn) {
      return;
    }
    const current = this.data;
    if (more && (this.loading || this.loadingMore || current === null || current.cursor.length === 0)) {
      return;
    }
    const sectionAtStart = this.section;
    const generation = ++this.generation;
    if (more) {
      this.loadingMore = true;
    } else {
      this.loading = true;
      this.errorMessage = '';
      this.errorKind = '';
      this.fromCache = false;
    }
    const cursor = more && current !== null ? current.cursor : '';
    try {
      const page = await ChaoxingService.loadSection(sectionAtStart, cursor);
      if (generation !== this.generation || sectionAtStart !== this.section) {
        return;
      }
      ChaoxingService.saveSectionCache(sectionAtStart, more && this.data !== null ? this.mergePage(this.data, page) : page);
      if (more && this.data !== null) {
        this.data = this.mergePage(this.data, page);
      } else {
        this.data = page;
      }
      this.fromCache = false;
      this.errorMessage = '';
      this.errorKind = '';
    } catch (e) {
      if (generation !== this.generation || sectionAtStart !== this.section) {
        return;
      }
      const failure = e instanceof ChaoxingException ? e : new ChaoxingException(ChaoxingFailure.Unavailable);
      this.errorMessage = failure.message;
      this.errorKind = failure.kind;
      if (!more) {
        const cached = ChaoxingService.cachedSection(sectionAtStart);
        if (cached !== null && failure.kind !== ChaoxingFailure.NotSignedIn) {
          this.data = cached;
          this.fromCache = true;
        } else {
          this.data = null;
        }
      }
    } finally {
      if (generation === this.generation) {
        this.loading = false;
        this.loadingMore = false;
      }
    }
  }

  private mergePage(existing: ChaoxingPageData, incoming: ChaoxingPageData): ChaoxingPageData {
    const map: Map<string, ChaoxingItem> = new Map<string, ChaoxingItem>();
    for (const item of existing.items) {
      map.set(item.id, item);
    }
    for (const item of incoming.items) {
      map.set(item.id, item);
    }
    const items: ChaoxingItem[] = [];
    map.forEach((v: ChaoxingItem) => {
      items.push(v);
    });
    return { items: items, cursor: incoming.cursor, fetchedAt: incoming.fetchedAt };
  }

  private selectSection(next: ChaoxingSection): void {
    if (this.section === next) {
      return;
    }
    this.generation++;
    this.section = next;
    this.data = null;
    this.errorMessage = '';
    this.errorKind = '';
    this.fromCache = false;
    this.loadingMore = false;
    this.load(true, false);
  }

  private errorAction(): void {
    if (this.errorKind === ChaoxingFailure.Authentication) {
      this.confirmLogin();
    } else if (this.errorKind === ChaoxingFailure.Verification) {
      this.openWeb('学习通安全验证', 'https://i.chaoxing.com/base');
    } else {
      this.load(true, false);
    }
  }

  private errorActionLabel(): string {
    if (this.errorKind === ChaoxingFailure.Authentication) {
      return '重新登录';
    }
    if (this.errorKind === ChaoxingFailure.Verification) {
      return '打开官方页面';
    }
    return '重试';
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
      Text('学习通')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .layoutWeight(1)
      if (this.signedIn) {
        Text('刷新')
          .fontSize(12)
          .fontColor(this.loading ? AppColor.textTertiary : AppColor.seed)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(AppColor.brandLight)
          .borderRadius(14)
          .onClick(() => {
            if (!this.loading) {
              this.load(true, false);
            }
          })
        Text('设置')
          .fontSize(12)
          .fontColor(AppColor.seed)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(AppColor.brandLight)
          .borderRadius(14)
          .margin({ left: 8 })
          .onClick(() => {
            router.pushUrl({ url: 'pages/ChaoxingSettingsPage' });
          })
      }
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private segmentBar() {
    Row() {
      ForEach(SECTION_ORDER, (item: ChaoxingSection) => {
        Text(sectionLabel(item))
          .fontSize(14)
          .fontWeight(this.section === item ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.section === item ? Color.White : AppColor.textSecondary)
          .textAlign(TextAlign.Center)
          .height(34)
          .layoutWeight(1)
          .backgroundColor(this.section === item ? AppColor.seed : Color.Transparent)
          .borderRadius(17)
          .onClick(() => {
            this.selectSection(item);
          })
      }, (item: ChaoxingSection) => item)
    }
    .width('100%')
    .padding(3)
    .backgroundColor('#E8EDF4')
    .borderRadius(20)
  }

  @Builder
  private unauthenticatedView() {
    Column({ space: 16 }) {
      Text('📚')
        .fontSize(44)
      Text('登录后可查看学习通课程、作业、考试和通知。')
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(21)
        .padding({ left: 32, right: 32 })
      Button('登录学习通')
        .fontSize(15)
        .height(42)
        .padding({ left: 26, right: 26 })
        .backgroundColor(AppColor.seed)
        .fontColor(Color.White)
        .onClick(() => {
          this.confirmLogin();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private fullErrorView() {
    Column({ space: 14 }) {
      Text('⚠')
        .fontSize(34)
        .fontColor(AppColor.warning)
      Text(this.errorMessage)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(21)
        .padding({ left: 28, right: 28 })
      Button(this.errorActionLabel())
        .fontSize(14)
        .height(38)
        .backgroundColor(AppColor.seed)
        .fontColor(Color.White)
        .onClick(() => {
          this.errorAction();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private statusBanner() {
    Row({ space: 8 }) {
      Text('⚠')
        .fontSize(14)
        .fontColor('#B25B00')
      Text(this.bannerText())
        .fontSize(12)
        .fontColor('#8A4B00')
        .lineHeight(18)
        .layoutWeight(1)
      if (this.errorMessage.length > 0) {
        Text(this.errorKind === ChaoxingFailure.Authentication ? '重登' : '重试')
          .fontSize(12)
          .fontColor(AppColor.seed)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            this.errorAction();
          })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 10, top: 8, bottom: 8 })
    .backgroundColor('#FFF4E3')
    .borderRadius(12)
    .margin({ bottom: 10 })
  }

  private bannerText(): string {
    const timeText = this.data !== null && this.data.fetchedAt > 0 ?
      `同步于 ${formatChaoxingTime(this.data.fetchedAt)}` : '';
    if (this.errorMessage.length > 0) {
      return timeText.length > 0 ? `${this.errorMessage}（${timeText}）` : this.errorMessage;
    }
    return timeText;
  }

  @Builder
  private itemCard(item: ChaoxingItem) {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Text(item.title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .lineHeight(22)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.section === ChaoxingSection.Notices && item.unread) {
          Text('未读')
            .fontSize(11)
            .fontColor(Color.White)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor('#E65C2E')
            .borderRadius(999)
        } else if (this.section !== ChaoxingSection.Courses && this.section !== ChaoxingSection.Notices &&
          item.statusText.length > 0) {
          Text(item.statusText)
            .fontSize(11)
            .fontColor(needsChaoxingAction(item.status) ? Color.White : AppColor.textSecondary)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(needsChaoxingAction(item.status) ? AppColor.seed : '#EDF1F6')
            .borderRadius(999)
        }
      }
      .width('100%')

      if (item.courseName.length > 0) {
        Text(item.courseName)
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (item.at > 0) {
        Text(`${item.estimated ? '约 ' : ''}${formatChaoxingTime(item.at)}`)
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
    .margin({ bottom: 10 })
    .onClick(() => {
      this.openItem(item);
    })
  }

  @Builder
  private paginationFooter() {
    if (this.section === ChaoxingSection.Notices && this.data !== null && this.data.items.length > 0) {
      Row() {
        if (this.loadingMore) {
          Row({ space: 8 }) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(AppColor.seed)
            Text('加载中…')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
          }
        } else if (this.data.cursor.length > 0) {
          Text('加载更多')
            .fontSize(13)
            .fontColor(AppColor.seed)
            .padding({ left: 20, right: 20, top: 8, bottom: 8 })
            .backgroundColor(AppColor.brandLight)
            .borderRadius(16)
            .onClick(() => {
              this.load(true, true);
            })
        } else {
          Text('没有更多了')
            .fontSize(12)
            .fontColor(AppColor.textTertiary)
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 6, bottom: 12 })
    }
  }

  @Builder
  private authenticatedBody() {
    Column() {
      Column() {
        this.segmentBar()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 8 })

      if (this.loading && this.data === null) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(34)
            .height(34)
            .color(AppColor.seed)
          Text('正在加载学习通数据…')
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.data === null && this.errorMessage.length > 0) {
        this.fullErrorView()
      } else if (this.data !== null && this.data.items.length === 0) {
        Scroll() {
          Column({ space: 12 }) {
            if (this.errorMessage.length > 0) {
              this.statusBanner()
            }
            Blank().height(50)
            Text('📭')
              .fontSize(38)
            Text(emptyMessage(this.section))
              .fontSize(14)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 24 })
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
      } else {
        Scroll() {
          Column() {
            if (this.errorMessage.length > 0 || this.fromCache) {
              this.statusBanner()
            }
            if (this.data !== null) {
              ForEach(this.data.items, (item: ChaoxingItem) => {
                this.itemCard(item)
              }, (item: ChaoxingItem) => item.id)
            }
            this.paginationFooter()
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 20 })
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Column() {
      this.headerBar()
      if (!this.signedIn) {
        this.unauthenticatedView()
      } else {
        this.authenticatedBody()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}