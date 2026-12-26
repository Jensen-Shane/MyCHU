import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const OPAC_HOME: string = 'http://opac.chd.edu.cn/';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 图书馆服务（OPAC）：对齐原版 LibraryPage + AuthenticatedWebViewCapability。
 * 打开 OPAC 公共首页并播种学校统一身份根 Cookie；用户点「我的借阅」→「统一认证」时，
 * 由 WebView 走 ids CAS -> 超星认证桥 -> OPAC 回调并自动建立 OPAC 会话（免手输）。
 */
@Entry
@Component
struct LibraryPage {
  @State ready: boolean = false;
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  @State entryUrl: string = OPAC_HOME;
  @State webGen: number = 0;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.bootstrap();
  }

  onBackPress(): boolean {
    try {
      if (this.ready && this.errorText.length === 0 && this.ctl.accessBackward()) {
        this.ctl.backward();
        return true;
      }
    } catch (e) {
      // 无法访问历史栈时交回系统返回。
    }
    return false;
  }

  // 保留 WebView 中 OPAC 的持久化会话，避免每次进入图书馆都要重新点统一认证。

  private async bootstrap(): Promise<void> {
    this.ready = false;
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
    this.entryUrl = OPAC_HOME;
    this.webGen = Date.now() % 1000000;
    this.ready = true;
    hilog.info(0x0000, TAG, 'library open with ensured session');
  }

  private reload(): void {
    this.bootstrap();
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
        this.ctl.refresh();
      } catch (e) {
        try {
          this.ctl.loadUrl(OPAC_HOME);
        } catch (e2) {
          this.loading = false;
          this.errorText = '页面打开失败，请返回后重试。';
        }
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
      Text('图书馆服务')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('刷新')
        .fontSize(14)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .onClick(() => {
          this.reload();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 12, top: 6, bottom: 6 })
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
        if (this.ready && this.errorText.length === 0) {
          Web({ src: this.entryUrl, controller: this.ctl })
            .id(`library_web_${this.webGen}`)
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .zoomAccess(true)
            .metaViewport(true)
            .mixedMode(MixedMode.All)
            .darkMode(WebDarkMode.Off)
            .forceDarkAccess(false)
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'library begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'library end %{public}s', event.url);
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
              hilog.info(0x0000, TAG, 'library error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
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