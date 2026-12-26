import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const CAS_AUTHORIZE: string =
  'https://zhsoc.zhihuishu.com/api/authorize?source=chd&targetUrl=' +
  encodeURIComponent('https://cloudapi.polymas.com/oauth/login/ssoLogin?redirect=' +
    encodeURIComponent('https://onlineservice-api.zhihuishu.com/gateway/f/v1/login/gologin'));
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 智慧树：对齐原版校内统一身份入口，宿主只播种统一身份根 Cookie，
 * 打开智慧树官方授权地址；校内 CAS 换票、智慧树会话建立与跳转由站点自行完成，
 * 最终进入智慧树官方移动端页面（共享课 / 翻转课 / 智课 / 作业考试）。
 */
@Entry
@Component
struct ZhihuishuPage {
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
    hilog.info(0x0000, TAG, 'zhs open %{public}s', CAS_AUTHORIZE);
  }

  onBackPress(): boolean {
    try {
      if (this.restored && this.errorText.length === 0 && this.ctl.accessBackward()) {
        this.ctl.backward();
        return true;
      }
    } catch (e) {
      // 无法访问历史栈时交回系统返回。
    }
    return false;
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
      this.ctl.loadUrl(CAS_AUTHORIZE);
    } catch (e) {
      // 首次失败时 Web 组件尚未创建，由 build 直接以 CAS_AUTHORIZE 渲染。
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
        this.ctl.loadUrl(CAS_AUTHORIZE);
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
      Text('智慧树')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('官方')
        .fontSize(11)
        .fontColor(AppColor.seed)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(12)
      Text('刷新')
        .fontSize(14)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 6, top: 6, bottom: 6 })
        .onClick(() => {
          if (this.restored && this.errorText.length === 0) {
            try {
              this.ctl.refresh();
            } catch (e) {
              // 忽略刷新异常。
            }
          } else {
            this.reload();
          }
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
        if (this.restored && this.errorText.length === 0) {
          Web({ src: CAS_AUTHORIZE, controller: this.ctl })
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .userAgent(MOBILE_UA)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .zoomAccess(true)
            .initialScale(80)
            .metaViewport(true)
            .mixedMode(MixedMode.All)
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'zhs begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'zhs end %{public}s', event.url);
              if (AuthService.isLoginRedirectUrl(event.url) ||
                event.url.indexOf('passport.zhihuishu.com/login') >= 0) {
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
              if (code !== -3) {
                hilog.info(0x0000, TAG, 'zhs err %{public}d %{public}s',
                  code, event.error.getErrorInfo());
              }
            })
          if (this.loading && this.progress > 0 && this.progress < 100) {
            Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
              .width('100%')
              .height(2)
              .color(AppColor.seed)
          }
        } else if (this.errorText.length > 0) {
          this.errorOverlay()
        } else {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(40)
              .height(40)
              .color(AppColor.seed)
            Text('正在登录智慧树…')
              .fontSize(14)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}