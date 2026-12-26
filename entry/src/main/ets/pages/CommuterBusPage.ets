import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const BUS_LOGIN: string = 'https://bus.chd.edu.cn/bus-api/v1/login';
const BUS_SELECT: string = 'https://bus.chd.edu.cn/bus/select';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 通勤车：对齐原版 CommuterBusPage（AuthenticatedWebViewCapability + commuterBus 服务定义）。
 * 播种统一身份认证根 Cookie 后打开 CAS 登录入口，由服务端换票并回到通勤车调度管理系统页面；
 * 若回跳地址带 access_token，则用该令牌进入业务页面。
 */
@Entry
@Component
struct CommuterBusPage {
  @State ready: boolean = false;
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  @State entryUrl: string = BUS_LOGIN;
  @State webGen: number = 0;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private stage: number = 0;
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

  private async bootstrap(): Promise<void> {
    this.ready = false;
    this.loading = true;
    this.progress = 0;
    this.errorText = '';
    this.stage = 0;
    this.authGuard.reset();
    const res = await AuthService.ensureWebSession();
    if (!res.ok) {
      this.loading = false;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
      return;
    }
    this.entryUrl = BUS_LOGIN;
    this.webGen = Date.now() % 1000000;
    this.ready = true;
    hilog.info(0x0000, TAG, 'bus open with ensured session');
  }

  private reload(): void {
    this.bootstrap();
  }

  private async handleAuthRedirect(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    this.loading = true;
    this.stage = 0;
    const res = await this.authGuard.recover(() => {
      this.errorText = '';
      this.loading = true;
      this.stage = 0;
      try {
        this.ctl.loadUrl(BUS_LOGIN);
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

  private handleFinalUrl(url: string): void {
    if (this.stage >= 1) {
      return;
    }
    // 统一身份认证会话过期：先静默恢复并重新同步 Cookie，再回到通勤车登录入口换票。
    if (url.indexOf('ids.chd.edu.cn') >= 0) {
      if (AuthService.isLoginRedirectUrl(url)) {
        this.handleAuthRedirect();
      }
      return;
    }
    if (url.indexOf('bus.chd.edu.cn') < 0) {
      return;
    }
    this.authGuard.markHealthy();
    // 情况一：服务端已 302 到带 access_token 的业务页（或业务页自身）。
    if (url.indexOf('/bus/select') >= 0 || url.indexOf('access_token=') >= 0) {
      this.stage = 2;
      hilog.info(0x0000, TAG, 'bus authenticated url=%{public}s', url);
      return;
    }
    // 情况二：登录接口直接返回了 JSON（含 access_token），解析后带令牌进入业务页。
    if (url.indexOf('/bus-api/v1/login') >= 0 && url.indexOf('ticket=') >= 0) {
      this.stage = 1;
      this.ctl.runJavaScript('document.body.innerText||document.documentElement.innerText||""').then((text: string) => {
        hilog.info(0x0000, TAG, 'bus login body=%{public}s', text.length > 200 ? text.substring(0, 200) : text);
        try {
          const obj = JSON.parse(text) as Record<string, Object>;
          const data = obj['data'] as Record<string, Object> | undefined;
          let token = '';
          if (typeof obj['access_token'] === 'string') {
            token = obj['access_token'] as string;
          } else if (data !== undefined && typeof data['access_token'] === 'string') {
            token = data['access_token'] as string;
          }
          if (token.length > 0) {
            const target = `${BUS_SELECT}?access_token=${encodeURIComponent(token)}`;
            this.stage = 2;
            this.ctl.loadUrl(target);
          }
        } catch (e) {
          hilog.info(0x0000, TAG, 'bus login parse err %{public}s', JSON.stringify(e));
        }
      }).catch((e: Object) => {
        hilog.info(0x0000, TAG, 'bus login read err %{public}s', JSON.stringify(e));
      });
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
      Text('通勤车')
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
            .id(`bus_web_${this.webGen}`)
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
              hilog.info(0x0000, TAG, 'bus begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'bus end %{public}s', event.url);
              this.handleFinalUrl(event.url);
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
              hilog.info(0x0000, TAG, 'bus error code=%{public}d info=%{public}s', code, info);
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