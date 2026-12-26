import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const ENTRY_URL: string = 'http://chdsyxk.chd.edu.cn:8088/apk/App/login/login.html';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 对齐原版 ExperimentCourseSelectionPage：
 * 在 chdsyxk.chd.edu.cn:8088 的 /apk/ 页面于 document-start 注入
 * CHUSYXKhelper.user.js（解除同步 XHR 卡死、列表缓存、一键完成等）。
 */
@Entry
@Component
struct ExperimentCoursePage {
  @State restored: boolean = false;
  @State scriptReady: boolean = false;
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  @State canGoBack: boolean = false;
  @State canGoForward: boolean = false;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private helperScript: string = '';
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
    if (!this.loadScript()) {
      this.loading = false;
      this.errorText = '选课助手加载失败，请重试。';
      return;
    }
    this.restored = true;
    hilog.info(0x0000, TAG, 'experiment open %{public}s', ENTRY_URL);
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

  private loadScript(): boolean {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const bytes = ctx.resourceManager.getRawFileContentSync('CHUSYXKhelper.user.js');
      const decoder = util.TextDecoder.create('utf-8');
      const source = decoder.decodeToString(bytes);
      this.helperScript = `(() => {
  if (location.protocol !== 'http:' ||
      location.hostname !== 'chdsyxk.chd.edu.cn' ||
      location.port !== '8088' ||
      !location.pathname.toLowerCase().startsWith('/apk/')) return;
${source}
})();`;
      this.scriptReady = true;
      return true;
    } catch (e) {
      hilog.info(0x0000, TAG, 'experiment helper load err %{public}s', JSON.stringify(e));
      this.scriptReady = false;
      return false;
    }
  }

  private syncNav(): void {
    try {
      this.canGoBack = this.ctl.accessBackward();
      this.canGoForward = this.ctl.accessForward();
    } catch (e) {
      // 控制器未绑定时忽略
    }
  }

  private goBack(): void {
    if (!this.canGoBack) {
      return;
    }
    try {
      this.ctl.backward();
    } catch (e) {
      hilog.info(0x0000, TAG, 'experiment back err %{public}s', JSON.stringify(e));
    }
    setTimeout(() => {
      this.syncNav();
    }, 250);
  }

  private goForward(): void {
    if (!this.canGoForward) {
      return;
    }
    try {
      this.ctl.forward();
    } catch (e) {
      hilog.info(0x0000, TAG, 'experiment forward err %{public}s', JSON.stringify(e));
    }
    setTimeout(() => {
      this.syncNav();
    }, 250);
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
    if (!this.scriptReady && !this.loadScript()) {
      this.loading = false;
      this.errorText = '选课助手加载失败，请重试。';
      return;
    }
    if (!this.scriptReady) {
      // Web 组件尚未创建时，下一次 build 会随 scriptReady 挂载入口
      return;
    }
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

  private async retryHelper(): Promise<void> {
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
    if (!this.loadScript()) {
      this.loading = false;
      this.errorText = '选课助手加载失败，请重试。';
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
      Text('实验选课')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('选课助手')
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
          if (!this.scriptReady) {
            this.retryHelper();
          } else {
            this.reload();
          }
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
        if (this.restored && this.scriptReady) {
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
            .javaScriptOnDocumentStart([
              {
                script: this.helperScript,
                scriptRules: ['*']
              }
            ])
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'experiment begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'experiment end %{public}s', event.url);
              if (AuthService.isLoginRedirectUrl(event.url)) {
                this.handleAuthRedirect();
              } else {
                this.authGuard.markHealthy();
              }
              this.syncNav();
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
              hilog.info(0x0000, TAG, 'experiment error code=%{public}d info=%{public}s', code, info);
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
        } else {
          this.errorOverlay()
        }

        if (this.errorText.length > 0 && this.restored && this.scriptReady) {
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