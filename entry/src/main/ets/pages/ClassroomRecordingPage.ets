import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  CLASSROOM_RECORDING_API,
  CLASSROOM_RECORDING_HOME,
  CLASSROOM_RECORDING_LOGIN,
  ClassroomRecordingAuthError,
  ClassroomRecordingService
} from '../services/ClassroomRecordingService';

const TAG: string = 'MyCHU';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';
const LIVE_URL: string = CLASSROOM_RECORDING_HOME + '#/liveList';

/**
 * 对齐原版 ClassroomRecordingPage + AuthenticatedWebViewCapability：
 * 隐藏 WebView 带统一身份 Cookie 走 CAS 换取 zlb 服务会话，
 * 原生换 jwt_token 后注入 sessionStorage，再用可见 WebView 打开课堂直播列表。
 */
@Entry
@Component
struct ClassroomRecordingPage {
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  @State viewerActive: boolean = false;
  @State token: string = '';
  private bootstrapCtl: webview.WebviewController = new webview.WebviewController();
  private viewerCtl: webview.WebviewController = new webview.WebviewController();
  private bootstrapStarted: boolean = false;
  private bootstrapHandled: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.startBootstrap();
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

  private async startBootstrap(): Promise<void> {
    this.errorText = '';
    this.loading = true;
    this.progress = 0;
    this.viewerActive = false;
    this.token = '';
    this.bootstrapHandled = false;
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.errorText = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    if (!this.bootstrapStarted) {
      this.bootstrapStarted = true;
      return;
    }
    try {
      this.bootstrapCtl.loadUrl(CLASSROOM_RECORDING_LOGIN);
    } catch (e) {
      this.loading = false;
      this.errorText = '会话刷新失败，请返回重试。';
      hilog.info(0x0000, TAG, 'record bootstrap load err %{public}s', JSON.stringify(e));
    }
  }

  private async recoverRecordingAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    this.bootstrapHandled = true;
    const res = await this.authGuard.recover(() => {
      this.viewerActive = false;
      this.token = '';
      this.errorText = '';
      this.loading = true;
      this.progress = 0;
      this.bootstrapHandled = false;
      this.bootstrapStarted = true;
      try {
        this.bootstrapCtl.loadUrl(CLASSROOM_RECORDING_LOGIN);
      } catch (e) {
        this.loading = false;
        this.errorText = '会话刷新失败，请返回重试。';
      }
    });
    if (!res.ok) {
      this.loading = false;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
    }
  }

  private onBootstrapPageEnd(url: string): void {
    hilog.info(0x0000, TAG, 'record cas end %{public}s', this.safeUrl(url));
    if (AuthService.isLoginRedirectUrl(url)) {
      this.recoverRecordingAuth();
      return;
    }
    if (this.bootstrapHandled) {
      return;
    }
    if (url.indexOf('://zlb.chd.edu.cn') < 0) {
      return;
    }
    if (url.indexOf('/jy-mobile-resourcemanage-ui') < 0) {
      return;
    }
    let cookie = '';
    try {
      // 服务 Cookie 的 Path 为 /jy-application-resourcemanage，必须用该路径下的 URL 读取。
      cookie = webview.WebCookieManager.fetchCookieSync(CLASSROOM_RECORDING_API);
    } catch (e) {
      hilog.info(0x0000, TAG, 'record cookie read err %{public}s', JSON.stringify(e));
    }
    if (!ClassroomRecordingService.importRecordingCookies(cookie)) {
      hilog.info(0x0000, TAG, 'record cookie not ready len=%{public}d', cookie.length);
      return;
    }
    this.bootstrapHandled = true;
    this.authGuard.markHealthy();
    this.exchangeToken();
  }

  private async exchangeToken(): Promise<void> {
    try {
      const result = await ClassroomRecordingService.fetchToken();
      this.token = result.token;
      const seeded = ClassroomRecordingService.seedRecordingCookies();
      hilog.info(0x0000, TAG, 'record viewer ready tokenLen=%{public}d seeded=%{public}d',
        result.token.length, seeded);
      this.errorText = '';
      this.loading = true;
      this.progress = 0;
      this.viewerActive = true;
    } catch (e) {
      let msg = '课堂实录初始化失败，请重试。';
      if (e instanceof ClassroomRecordingAuthError) {
        this.recoverRecordingAuth();
        return;
      } else if (e instanceof Error && e.message.length > 0) {
        msg = e.message;
      }
      this.loading = false;
      this.errorText = msg;
      hilog.info(0x0000, TAG, 'record token failed %{public}s', msg);
    }
  }

  private reload(): void {
    this.startBootstrap();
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
      Text('课堂实录')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('刷新')
        .fontSize(12)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(14)
        .onClick(() => {
          if (!this.loading) {
            this.reload();
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private loadingOverlay() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(42)
        .height(42)
        .color(AppColor.seed)
      Text(this.viewerActive ? '正在打开课堂实录…' : '正在进入课堂实录…')
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(AppColor.card)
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
    .backgroundColor(AppColor.card)
  }

  build() {
    Column() {
      this.headerBar()
      Stack({ alignContent: Alignment.TopStart }) {
        // 隐藏 WebView：只负责用统一身份 Cookie 完成 CAS，常驻以便刷新时复用；
        // 首次必须等 ensureWebSession 写入新 Cookie 后再创建，避免带着过期会话撞上登录页。
        if (this.bootstrapStarted) {
          Web({ src: CLASSROOM_RECORDING_LOGIN, controller: this.bootstrapCtl })
            .width(1)
            .height(1)
            .opacity(0)
            .position({ x: 0, y: 0 })
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .onPageEnd((event) => {
              this.onBootstrapPageEnd(event.url);
            })
            .onErrorReceive((event) => {
              if (!event.request.isMainFrame()) {
                return;
              }
              const code = event.error.getErrorCode();
              if (code === -3) {
                return;
              }
              hilog.info(0x0000, TAG, 'record cas error code=%{public}d', code);
              if (!this.bootstrapHandled && !this.viewerActive) {
                this.loading = false;
                this.errorText = '统一身份会话建立失败，请检查网络后重试。';
              }
            })
        }

        if (this.viewerActive) {
          Web({ src: LIVE_URL, controller: this.viewerCtl })
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .zoomAccess(true)
            .metaViewport(true)
            .mixedMode(MixedMode.All)
            .javaScriptOnDocumentStart([
              {
                script: ClassroomRecordingService.buildStorageSeedScript(this.token),
                scriptRules: ['*']
              }
            ])
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'record viewer begin %{public}s', this.safeUrl(event.url));
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'record viewer end %{public}s', this.safeUrl(event.url));
              if (AuthService.isLoginRedirectUrl(event.url)) {
                this.recoverRecordingAuth();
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
              hilog.info(0x0000, TAG, 'record viewer error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
        } else if (this.errorText.length === 0) {
          this.loadingOverlay()
        }

        if (this.errorText.length > 0) {
          this.errorOverlay()
        }

        if (this.loading && this.errorText.length === 0 && this.viewerActive) {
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