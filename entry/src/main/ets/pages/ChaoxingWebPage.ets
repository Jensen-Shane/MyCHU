import { promptAction, router } from '@kit.ArkUI';
import { url } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { ChaoxingService } from '../services/ChaoxingService';

const TAG: string = 'MyCHU';

function isChaoxingUrl(raw: string): boolean {
  try {
    const u = new url.URL(raw);
    const host = u.hostname.toLowerCase();
    return u.protocol === 'https:' && (host === 'chaoxing.com' || host.endsWith('.chaoxing.com'));
  } catch (e) {
    return false;
  }
}

/**
 * 学习通详情/官方页面 WebView：使用已保存会话播种 Cookie，仅放行 https://*.chaoxing.com。
 */
@Entry
@Component
struct ChaoxingWebPage {
  @State title: string = '学习通';
  @State entryUrl: string = '';
  @State ready: boolean = false;
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  private ctl: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    try {
      const params = router.getParams() as Record<string, Object>;
      const t = params['title'];
      const u = params['url'];
      if (typeof t === 'string' && t.length > 0) {
        this.title = t;
      }
      if (typeof u === 'string') {
        this.entryUrl = u;
      }
    } catch (e) {
      this.entryUrl = '';
    }
    if (!isChaoxingUrl(this.entryUrl)) {
      this.loading = false;
      this.errorText = '不支持的学习通地址。';
      return;
    }
    const seeded = ChaoxingService.seedWebCookies();
    hilog.info(0x0000, TAG, 'chaoxing web open seeded=%{public}d', seeded);
    this.ready = true;
  }

  private reload(): void {
    if (this.entryUrl.length === 0) {
      return;
    }
    const hadError = this.errorText.length > 0;
    this.errorText = '';
    this.loading = true;
    this.progress = 0;
    try {
      if (hadError) {
        this.ctl.loadUrl(this.entryUrl);
      } else {
        this.ctl.refresh();
      }
    } catch (e) {
      this.loading = false;
      this.errorText = '页面打开失败，请返回后重试。';
    }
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
          this.reload();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private errorOverlay() {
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
      Button('重新加载')
        .fontSize(14)
        .height(38)
        .backgroundColor(AppColor.seed)
        .fontColor(Color.White)
        .onClick(() => {
          this.reload();
        })
      Button('返回')
        .fontSize(14)
        .height(38)
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .onClick(() => {
          router.back();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(AppColor.bg)
  }

  build() {
    Column() {
      this.headerBar()
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.ready && this.entryUrl.length > 0) {
          Web({ src: this.entryUrl, controller: this.ctl })
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .zoomAccess(true)
            .metaViewport(true)
            .mixedMode(MixedMode.All)
            .onLoadIntercept((event) => {
              const target = event.data.getRequestUrl();
              if (isChaoxingUrl(target) || target.startsWith('about:') || target.startsWith('data:')) {
                return false;
              }
              promptAction.showToast({ message: '仅支持打开学习通页面' });
              return true;
            })
            .onPageBegin(() => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd(() => {
              this.loading = false;
              this.progress = 100;
            })
            .onErrorReceive((event) => {
              if (!event.request.isMainFrame()) {
                return;
              }
              const code = event.error.getErrorCode();
              if (code === -3) {
                return;
              }
              const info = event.error.getErrorInfo();
              hilog.info(0x0000, TAG, 'chaoxing web error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
        } else if (this.errorText.length === 0) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(34)
              .height(34)
              .color(AppColor.seed)
            Text('正在打开学习通…')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
        }

        if (this.errorText.length > 0) {
          this.errorOverlay()
        }

        if (this.loading && this.errorText.length === 0 && this.ready) {
          Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(3)
            .color(AppColor.seed)
            .backgroundColor('rgba(10,92,173,0.12)')
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}