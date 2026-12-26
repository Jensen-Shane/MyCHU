import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import { WozaichangdaService } from '../services/WozaichangdaService';

const TAG: string = 'MyCHU';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请返回「我在长大」刷新应用列表后再试。';

/**
 * 「我在长大」单个应用的认证 WebView：使用列表拉取时换到的 gwwzxy 会话 Cookie。
 */
@Entry
@Component
struct CampusAppWebPage {
  @State title: string = '我在长大';
  @State entryUrl: string = '';
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  @State ready: boolean = false;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private authGuard: WebAuthGuard = new WebAuthGuard();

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
    if (this.entryUrl.length === 0) {
      this.loading = false;
      this.errorText = '应用入口地址无效，请返回重试。';
      return;
    }
    this.bootstrap();
  }

  private async bootstrap(): Promise<void> {
    this.ready = false;
    this.loading = true;
    this.errorText = '';
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.errorText = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    const seeded = WozaichangdaService.seedWebCookies();
    hilog.info(0x0000, TAG, 'wozai web open seeded=%{public}d', seeded);
    this.ready = true;
  }

  private async handleAuthRedirect(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    this.loading = true;
    const res = await this.authGuard.recover(() => {
      this.errorText = '';
      this.loading = true;
      try {
        this.ctl.loadUrl(this.entryUrl);
      } catch (e) {
        this.loading = false;
        this.errorText = '页面打开失败，请返回后重试。';
      }
    });
    if (!res.ok) {
      this.loading = false;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
    }
  }

  private safeUrl(raw: string): string {
    let u = raw;
    const hash = u.indexOf('#');
    if (hash >= 0) {
      u = u.substring(0, hash);
    }
    const q = u.indexOf('?');
    if (q >= 0) {
      u = u.substring(0, q);
    }
    return u;
  }

  private async reload(): Promise<void> {
    if (this.entryUrl.length === 0) {
      return;
    }
    const hadError = this.errorText.length > 0;
    this.errorText = '';
    this.loading = true;
    this.progress = 0;
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.errorText = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    if (!this.ready) {
      // 首次创建 Web 组件会按 src 自动加载，等挂载后再操作 controller。
      this.ready = true;
      return;
    }
    try {
      WozaichangdaService.seedWebCookies();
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
        if (this.ready) {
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
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'wozai web begin %{public}s', this.safeUrl(event.url));
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'wozai web end %{public}s', this.safeUrl(event.url));
              if (AuthService.isLoginRedirectUrl(event.url)) {
                this.handleAuthRedirect();
              } else {
                this.authGuard.markHealthy();
              }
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
              hilog.info(0x0000, TAG, 'wozai web error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
        } else {
          this.errorOverlay()
        }

        if (this.errorText.length > 0 && this.ready) {
          this.errorOverlay()
        }

        if (this.loading && this.errorText.length === 0) {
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