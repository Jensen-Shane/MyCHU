import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const ENTRY_URL: string = 'https://mobile2.chd.edu.cn/';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 对齐原版 TronclassMobilePage：
 * 宿主只播种统一身份根 Cookie，打开 mobile2.chd.edu.cn 静态 SPA，
 * OAuth/CAS 跳转和会话建立均由站点自行完成。
 */
@Entry
@Component
struct TronclassPage {
  @State restored: boolean = false;
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  private ctl: webview.WebviewController = new webview.WebviewController();
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.bootstrap();
  }

  private async bootstrap(): Promise<void> {
    this.restored = false;
    this.loading = true;
    this.progress = 0;
    this.errorText = '';
    this.authGuard.reset();
    const res = await AuthService.ensureWebSession();
    if (!res.ok) {
      this.loading = false;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
      return;
    }
    this.restored = true;
    hilog.info(0x0000, TAG, 'tronclass open %{public}s', ENTRY_URL);
  }

  private async reload(): Promise<void> {
    this.errorText = '';
    this.loading = true;
    this.progress = 0;
    this.authGuard.reset();
    const res = await AuthService.ensureWebSession();
    if (!res.ok) {
      this.loading = false;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
      return;
    }
    this.restored = true;
    try {
      this.ctl.refresh();
    } catch (e) {
      try {
        this.ctl.loadUrl(ENTRY_URL);
      } catch (e2) {
        this.loading = false;
        this.errorText = '页面打开失败，请返回后重试。';
      }
    }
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
        this.ctl.loadUrl(ENTRY_URL);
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
      Text('畅课')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('移动端')
        .fontSize(11)
        .fontColor(AppColor.seed)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(12)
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
        if (this.restored) {
          Web({ src: ENTRY_URL, controller: this.ctl })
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
              hilog.info(0x0000, TAG, 'tronclass begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'tronclass end %{public}s', event.url);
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
              hilog.info(0x0000, TAG, 'tronclass error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
        } else {
          this.errorOverlay()
        }

        if (this.errorText.length > 0 && this.restored) {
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