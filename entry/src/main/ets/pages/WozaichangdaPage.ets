import { router, promptAction } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  CampusAppCategory,
  CampusAppEntry,
  CampusAppAuthError,
  WozaichangdaService
} from '../services/WozaichangdaService';

const TAG: string = 'MyCHU';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 对齐原版 WozaichangdaPage：原生分类应用列表。
 * 用一个隐藏 WebView 带着统一身份 Cookie 走完 CAS（拿到 gwwzxy 的 JWSESSION），
 * 再把 Cookie 交给原生 HttpClient 调 getHomeApps；点击应用用认证 WebView 打开 H5。
 */
@Entry
@Component
struct WozaichangdaPage {
  @State loading: boolean = true;
  @State errorText: string = '';
  @State categories: CampusAppCategory[] = [];
  @State webActive: boolean = false;
  private bootstrapUrl: string = WozaichangdaService.buildCasBootstrapUrl();
  private ctl: webview.WebviewController = new webview.WebviewController();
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
    this.loading = true;
    this.errorText = '';
    this.bootstrapHandled = false;
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.errorText = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    if (this.webActive) {
      try {
        this.ctl.loadUrl(this.bootstrapUrl);
      } catch (e) {
        this.loading = false;
        this.errorText = '会话刷新失败，请返回重试。';
      }
    } else {
      this.webActive = true;
    }
  }

  private async recoverBootstrapAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    this.bootstrapHandled = true;
    const res = await this.authGuard.recover(() => {
      this.errorText = '';
      this.loading = true;
      this.bootstrapHandled = false;
      this.webActive = true;
      try {
        this.ctl.loadUrl(this.bootstrapUrl);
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
    hilog.info(0x0000, TAG, 'wozai cas end %{public}s', this.safeUrl(url));
    if (url.indexOf('://ids.chd.edu.cn') >= 0 || url.indexOf('://identity.chd.edu.cn') >= 0) {
      this.recoverBootstrapAuth();
      return;
    }
    if (this.bootstrapHandled) {
      return;
    }
    if (url.indexOf('://gwwzxy.chd.edu.cn') < 0) {
      return;
    }
    let cookie = '';
    try {
      cookie = webview.WebCookieManager.fetchCookieSync('https://gwwzxy.chd.edu.cn');
    } catch (e) {
      hilog.info(0x0000, TAG, 'wozai cas cookie read err %{public}s', JSON.stringify(e));
    }
    if (!WozaichangdaService.importCampusCookies(cookie)) {
      // casLogin 中间页可能还在跳转，等下一个落地页再读取
      hilog.info(0x0000, TAG, 'wozai cas cookie not ready len=%{public}d', cookie.length);
      return;
    }
    this.bootstrapHandled = true;
    this.authGuard.markHealthy();
    hilog.info(0x0000, TAG, 'wozai cas ok cookieLen=%{public}d', cookie.length);
    this.loadApps();
  }

  private async loadApps(): Promise<void> {
    const jw = WozaichangdaService.campusCookieValue('JWSESSION');
    try {
      const result = await WozaichangdaService.fetchAppsWithCookie(jw);
      this.categories = result;
      let count = 0;
      const names: string[] = [];
      for (const cat of result) {
        count += cat.apps.length;
        names.push(cat.name);
      }
      hilog.info(0x0000, TAG, 'wozai apps loaded categories=%{public}d apps=%{public}d names=%{public}s',
        result.length, count, names.join(','));
      this.errorText = '';
    } catch (e) {
      let msg = '加载失败，请检查网络后重试。';
      if (e instanceof CampusAppAuthError) {
        this.loading = true;
        this.recoverBootstrapAuth();
        return;
      } else if (e instanceof Error && e.message.length > 0) {
        msg = `加载失败：${e.message}`;
      }
      this.errorText = msg;
      hilog.info(0x0000, TAG, 'wozai apps failed %{public}s', msg);
    }
    this.loading = false;
  }

  private retry(): void {
    if (!this.loading) {
      this.startBootstrap();
    }
  }

  private openApp(app: CampusAppEntry): void {
    const uri = WozaichangdaService.resolveAppUri(app);
    if (uri.length === 0) {
      promptAction.showToast({ message: '该应用暂未配置入口地址' });
      return;
    }
    const seeded = WozaichangdaService.seedWebCookies();
    hilog.info(0x0000, TAG, 'wozai open name=%{public}s seeded=%{public}d', app.name, seeded);
    router.pushUrl({
      url: 'pages/CampusAppWebPage',
      params: { title: app.name.length > 0 ? app.name : '我在长大', url: uri }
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
      Text('我在长大')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text(this.loading ? '加载中' : '刷新')
        .fontSize(12)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(14)
        .onClick(() => {
          this.retry();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private stateView() {
    Column({ space: 14 }) {
      if (this.loading) {
        LoadingProgress()
          .width(42)
          .height(42)
          .color(AppColor.seed)
        Text('正在加载应用…')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
      } else {
        Text('⚠')
          .fontSize(34)
          .fontColor(AppColor.warning)
        Text(this.errorText.length > 0 ? this.errorText : '暂无应用')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
          .textAlign(TextAlign.Center)
          .lineHeight(21)
          .padding({ left: 28, right: 28 })
        if (this.errorText.length > 0) {
          Button('重新加载')
            .fontSize(14)
            .height(38)
            .backgroundColor(AppColor.seed)
            .fontColor(Color.White)
            .onClick(() => {
              this.retry();
            })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private appRow(app: CampusAppEntry) {
    Row() {
      Stack() {
        Text(app.name.length > 0 ? app.name.substring(0, 1) : '应')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.seed)
        if (app.icon.length > 0) {
          Image(app.icon)
            .width(40)
            .height(40)
            .borderRadius(8)
            .objectFit(ImageFit.Cover)
            .backgroundColor(AppColor.brandLight)
        }
      }
      .width(40)
      .height(40)
      .borderRadius(8)
      .backgroundColor(AppColor.brandLight)
      .clip(true)

      Text(app.name.length > 0 ? app.name : '未命名应用')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .margin({ left: 12 })
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Text('›')
        .fontSize(22)
        .fontColor(AppColor.textTertiary)
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 12, bottom: 12 })
    .backgroundColor(AppColor.card)
    .borderRadius(14)
    .onClick(() => {
      this.openApp(app);
    })
  }

  @Builder
  private contentView() {
    Column() {
      this.headerBar()
      if (this.categories.length === 0) {
        this.stateView()
      } else {
        List({ space: 8 }) {
          ForEach(this.categories, (cat: CampusAppCategory) => {
            ListItem() {
              Column() {
                if (cat.name.length > 0) {
                  Text(cat.name)
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppColor.seed)
                    .width('100%')
                    .padding({ left: 4, top: 10, bottom: 2 })
                }
                ForEach(cat.apps, (app: CampusAppEntry) => {
                  Row() {
                    this.appRow(app)
                  }
                  .width('100%')
                  .margin({ top: 8 })
                }, (app: CampusAppEntry, idx: number) => `${app.id}-${app.name}-${idx}`)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }, (cat: CampusAppCategory, idx: number) => `${cat.name}-${idx}`)
          ListItem() {
            Text(this.errorText.length > 0 ? `刷新失败：${this.errorText}` : '以上应用来自「我在长大」')
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 10, bottom: 18 })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, top: 2 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.contentView()
      if (this.webActive) {
        Web({ src: this.bootstrapUrl, controller: this.ctl })
          .width(1)
          .height(1)
          .opacity(0)
          .position({ x: 0, y: 0 })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .onPageBegin((event) => {
            hilog.info(0x0000, TAG, 'wozai cas begin %{public}s', this.safeUrl(event.url));
          })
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
            hilog.info(0x0000, TAG, 'wozai cas error code=%{public}d', code);
            if (!this.bootstrapHandled) {
              this.loading = false;
              this.errorText = '统一身份会话建立失败，请检查网络后重试。';
            }
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}