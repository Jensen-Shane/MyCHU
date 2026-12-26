import { router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import {
  ChaoxingAttachment,
  ChaoxingException,
  ChaoxingNoticeDetail,
  ChaoxingService
} from '../services/ChaoxingService';

/**
 * 学习通通知详情：原生调用官方详情接口，正文转纯文本，附件用已登录 WebView 打开。
 */
@Entry
@Component
struct ChaoxingNoticeDetailPage {
  @State noticeId: string = '';
  @State title: string = '通知详情';
  @State loading: boolean = true;
  @State errorText: string = '';
  @State detail: ChaoxingNoticeDetail | null = null;

  aboutToAppear(): void {
    try {
      const params = router.getParams() as Record<string, Object>;
      const id = params['id'];
      const t = params['title'];
      if (typeof id === 'string') {
        this.noticeId = id;
      }
      if (typeof t === 'string' && t.length > 0) {
        this.title = t;
      }
    } catch (e) {
      this.noticeId = '';
    }
    if (this.noticeId.length === 0) {
      this.loading = false;
      this.errorText = '通知编号无效。';
      return;
    }
    this.load();
  }

  private async load(): Promise<void> {
    this.loading = true;
    this.errorText = '';
    try {
      const result = await ChaoxingService.loadNoticeDetail(this.noticeId);
      this.detail = result;
    } catch (e) {
      if (e instanceof ChaoxingException) {
        this.errorText = e.message;
      } else {
        this.errorText = '通知详情加载失败，请稍后重试。';
      }
    } finally {
      this.loading = false;
    }
  }

  private openAttachment(att: ChaoxingAttachment): void {
    router.pushUrl({
      url: 'pages/ChaoxingWebPage',
      params: { title: att.name, url: att.url }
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
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text('刷新')
        .fontSize(12)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(14)
        .onClick(() => {
          this.load();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private attachmentsSection(atts: ChaoxingAttachment[]) {
    Column({ space: 10 }) {
      Text('附件')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.textSecondary)
        .width('100%')
      ForEach(atts, (att: ChaoxingAttachment, index: number) => {
        Row({ space: 10 }) {
          Text('📎')
            .fontSize(16)
          Text(att.name)
            .fontSize(14)
            .fontColor(AppColor.text)
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('打开')
            .fontSize(12)
            .fontColor(AppColor.seed)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(AppColor.brandLight)
            .borderRadius(12)
        }
        .width('100%')
        .padding(12)
        .backgroundColor(AppColor.card)
        .borderRadius(AppSize.cardRadius)
        .onClick(() => {
          this.openAttachment(att);
        })
      }, (att: ChaoxingAttachment, index: number) => `${index}:${att.url}`)
    }
    .width('100%')
  }

  build() {
    Column() {
      this.headerBar()
      if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(34)
            .height(34)
            .color(AppColor.seed)
          Text('正在加载通知…')
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.errorText.length > 0) {
        Column({ space: 14 }) {
          Text('⚠')
            .fontSize(34)
            .fontColor(AppColor.warning)
          Text(this.errorText)
            .fontSize(14)
            .fontColor(AppColor.textSecondary)
            .textAlign(TextAlign.Center)
            .lineHeight(21)
            .padding({ left: 28, right: 28 })
          Button('重试')
            .fontSize(14)
            .height(38)
            .backgroundColor(AppColor.seed)
            .fontColor(Color.White)
            .onClick(() => {
              this.load();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 16 }) {
            if (this.detail !== null) {
              Column({ space: 10 }) {
                Text(this.title)
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppColor.text)
                  .lineHeight(28)
                  .width('100%')
                Text(this.detail.text.length > 0 ? this.detail.text : '（正文为空）')
                  .fontSize(15)
                  .fontColor(AppColor.text)
                  .lineHeight(25)
                  .width('100%')
                  .copyOption(CopyOptions.LocalDevice)
              }
              .width('100%')
              .padding(16)
              .backgroundColor(AppColor.card)
              .borderRadius(AppSize.cardRadius)

              if (this.detail.attachments.length > 0) {
                this.attachmentsSection(this.detail.attachments)
              }
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 24 })
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}