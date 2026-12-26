import { promptAction, router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { Endpoints } from '../common/Endpoints';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.6778.200 Mobile Safari/537.36';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 教务系统（树维 EAMS）网页版：
 * 对齐原版 ShuweiWebViewPage：默认桌面 UA，使用统一身份 Cookie 免登录进入
 * home.action；底部提供后退 / 前进 / 刷新 / 桌面与移动 UA 切换。
 */
@Entry
@Component
struct AcademicWebPage {
  @State loading: boolean = true;
  @State progress: number = 0;
  @State canGoBack: boolean = false;
  @State canGoForward: boolean = false;
  @State desktopUA: boolean = true;
  @State errorText: string = '';
  @State webUrl: string = '';
  private ctl: webview.WebviewController = new webview.WebviewController();
  private restored: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();
  // 自行记录主框架顶层页面历史：教务系统使用 frameset，ArkWeb 原生历史会混入 iframe 条目
  private historyUrls: string[] = [];
  private historyIndex: number = -1;
  private historyNavigating: string = '';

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
    this.webUrl = `${Endpoints.academicAffairsHome}?_=${Date.now()}`;
    this.restored = true;
    hilog.info(0x0000, TAG, 'academic web open url=%{public}s', this.webUrl);
  }

  onPageShow(): void {
    this.syncNav();
  }

  onBackPress(): boolean {
    if (this.restored && this.errorText.length === 0 && this.canGoBack) {
      this.goBack();
      return true;
    }
    return false;
  }

  private currentUA(): string {
    return this.desktopUA ? DESKTOP_UA : MOBILE_UA;
  }

  private applyUA(): void {
    try {
      this.ctl.setCustomUserAgent(this.currentUA());
    } catch (e) {
      hilog.info(0x0000, TAG, 'academic web set ua err %{public}s', JSON.stringify(e));
    }
  }

  private syncNav(): void {
    if (this.historyIndex < 0) {
      this.canGoBack = false;
      this.canGoForward = false;
      return;
    }
    this.canGoBack = this.historyIndex > 0;
    this.canGoForward = this.historyIndex < this.historyUrls.length - 1;
  }

  private sameNavUrl(a: string, b: string): boolean {
    if (a === b) {
      return true;
    }
    const cut = (s: string): string => {
      const q = s.indexOf('?');
      return q >= 0 ? s.substring(0, q) : s;
    };
    return cut(a) === cut(b) && a.indexOf('home.action') >= 0;
  }

  private recordHistory(url: string): void {
    if (url.length === 0 || url === 'about:blank') {
      return;
    }
    if (this.historyNavigating.length > 0) {
      if (this.sameNavUrl(url, this.historyNavigating)) {
        this.historyNavigating = '';
        return;
      }
      // 历史跳转被服务端重定向到其他地址时，按本次跳转的实际结果入栈
      this.historyNavigating = '';
    }
    if (this.historyIndex >= 0 && this.sameNavUrl(this.historyUrls[this.historyIndex], url)) {
      return;
    }
    this.historyUrls = this.historyUrls.slice(0, this.historyIndex + 1);
    this.historyUrls.push(url);
    this.historyIndex = this.historyUrls.length - 1;
  }

  private loadHistoryAt(index: number): void {
    if (index < 0 || index >= this.historyUrls.length) {
      return;
    }
    this.historyIndex = index;
    const target = this.historyUrls[index];
    this.historyNavigating = target;
    this.errorText = '';
    this.loading = true;
    this.progress = 20;
    try {
      this.ctl.loadUrl(target);
    } catch (e) {
      this.loading = false;
      this.syncNav();
      promptAction.showToast({ message: '页面打开失败，请重试', duration: 1400 });
    }
    this.syncNav();
  }

  private goBack(): void {
    if (this.errorText.length > 0 || this.historyIndex <= 0) {
      return;
    }
    this.loadHistoryAt(this.historyIndex - 1);
  }

  private goForward(): void {
    if (this.errorText.length > 0 || this.historyIndex >= this.historyUrls.length - 1) {
      return;
    }
    this.loadHistoryAt(this.historyIndex + 1);
  }

  private reload(): void {
    if (this.errorText.length > 0) {
      this.retryEntry();
      return;
    }
    this.loading = true;
    this.progress = 0;
    try {
      this.ctl.refresh();
    } catch (e) {
      this.retryEntry();
    }
  }

  private async retryEntry(): Promise<void> {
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
    const url = `${Endpoints.academicAffairsHome}?_=${Date.now()}`;
    this.historyUrls = [];
    this.historyIndex = -1;
    this.historyNavigating = '';
    this.syncNav();
    this.applyUA();
    try {
      this.ctl.loadUrl(url);
    } catch (e) {
      this.loading = false;
      this.errorText = '页面打开失败，请返回后重试。';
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
      this.progress = 10;
      this.historyUrls = [];
      this.historyIndex = -1;
      this.historyNavigating = '';
      this.syncNav();
      try {
        this.ctl.loadUrl(`${Endpoints.academicAffairsHome}?_=${Date.now()}`);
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

  private toggleUA(): void {
    this.desktopUA = !this.desktopUA;
    this.applyUA();
    if (this.errorText.length > 0) {
      this.retryEntry();
    } else {
      try {
        this.ctl.refresh();
      } catch (e) {
        // 首屏未加载完成时切换 UA，刷新失败可忽略
      }
    }
    promptAction.showToast({
      message: this.desktopUA ? '已切换为桌面端视图' : '已切换为移动端视图',
      duration: 1200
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
      Text('教务系统')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text(this.desktopUA ? '桌面版' : '移动版')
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
  private bottomBar() {
    Row() {
      Column({ space: 2 }) {
        Text('‹')
          .fontSize(22)
          .fontColor(this.canGoBack ? AppColor.text : AppColor.textTertiary)
          .opacity(this.canGoBack ? 1 : 0.35)
        Text('后退')
          .fontSize(11)
          .fontColor(this.canGoBack ? AppColor.textSecondary : AppColor.textTertiary)
          .opacity(this.canGoBack ? 1 : 0.45)
      }
      .layoutWeight(1)
      .height(50)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.goBack();
      })

      Column({ space: 2 }) {
        Text('›')
          .fontSize(22)
          .fontColor(this.canGoForward ? AppColor.text : AppColor.textTertiary)
          .opacity(this.canGoForward ? 1 : 0.35)
        Text('前进')
          .fontSize(11)
          .fontColor(this.canGoForward ? AppColor.textSecondary : AppColor.textTertiary)
          .opacity(this.canGoForward ? 1 : 0.45)
      }
      .layoutWeight(1)
      .height(50)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.goForward();
      })

      Column({ space: 2 }) {
        Text('↻')
          .fontSize(19)
          .fontColor(AppColor.text)
        Text('刷新')
          .fontSize(11)
          .fontColor(AppColor.textSecondary)
      }
      .layoutWeight(1)
      .height(50)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.reload();
      })

      Column({ space: 2 }) {
        Text(this.desktopUA ? '▣' : '▯')
          .fontSize(18)
          .fontColor(AppColor.seed)
        Text(this.desktopUA ? '桌面版' : '移动版')
          .fontSize(11)
          .fontColor(AppColor.seed)
      }
      .layoutWeight(1)
      .height(50)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.toggleUA();
      })
    }
    .width('100%')
    .padding({ top: 2, bottom: 4 })
    .backgroundColor(AppColor.card)
    .border({ width: { top: 1 }, color: AppColor.divider })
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
          this.retryEntry();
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
        if (this.restored && this.webUrl.length > 0) {
          Web({ src: this.webUrl, controller: this.ctl })
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .geolocationAccess(true)
            .zoomAccess(true)
            .metaViewport(true)
            .mixedMode(MixedMode.All)
            .fileAccess(false)
            .onControllerAttached(() => {
              this.applyUA();
            })
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'academic web begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              hilog.info(0x0000, TAG, 'academic web end %{public}s', event.url);
              this.loading = false;
              this.progress = 100;
              if (AuthService.isLoginRedirectUrl(event.url)) {
                this.handleAuthRedirect();
                this.syncNav();
                return;
              }
              this.authGuard.markHealthy();
              this.recordHistory(event.url);
              this.syncNav();
            })
            .onWindowNew((event) => {
              const target = event.targetUrl;
              hilog.info(0x0000, TAG, 'academic web window new target=%{public}s', target);
              try {
                // 不在应用内新建窗口：在当前 WebView 中打开 target=_blank 链接
                event.handler.setWebController(null);
              } catch (e) {
                hilog.info(0x0000, TAG, 'academic web window handler err %{public}s', JSON.stringify(e));
              }
              if (target.length > 0) {
                try {
                  this.ctl.loadUrl(target);
                } catch (e2) {
                  hilog.info(0x0000, TAG, 'academic web window load err %{public}s', JSON.stringify(e2));
                }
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
              hilog.info(0x0000, TAG, 'academic web error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
            .onHttpErrorReceive((event) => {
              if (!event.request.isMainFrame()) {
                return;
              }
              const code = event.response.getResponseCode();
              hilog.info(0x0000, TAG, 'academic web http status=%{public}d url=%{public}s',
                code, event.request.getRequestUrl());
              if (code === 401 || code === 403) {
                this.handleAuthRedirect();
              }
              // 其余 4xx/5xx 交由教务网页自身呈现错误内容，避免打断 frameset/历史导航
            })
        } else {
          this.errorOverlay()
        }

        if (this.errorText.length > 0 && this.restored && this.webUrl.length > 0) {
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

      this.bottomBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}