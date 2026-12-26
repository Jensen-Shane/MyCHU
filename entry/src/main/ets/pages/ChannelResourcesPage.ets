import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';

const TAG: string = 'MyCHU';
const ENTRY_URL: string = 'https://qbot.evian.asia/';

/**
 * 频道资料站：用 WebView 直接打开 chu 校园频道资源管理站点（qbot.evian.asia）。
 * 站点自身提供资料列表、搜索、标签、下载与账号登录；WebView 持久化 Cookie，登录一次即可保留会话。
 */
@Entry
@Component
struct ChannelResourcesPage {
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  private ctl: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    hilog.info(0x0000, TAG, 'channel open %{public}s', ENTRY_URL);
  }

  onBackPress(): boolean {
    try {
      if (this.errorText.length === 0 && this.ctl.accessBackward()) {
        this.ctl.backward();
        return true;
      }
    } catch (e) {
      // 无法访问历史栈时交回系统返回。
    }
    return false;
  }

  private reload(): void {
    this.errorText = '';
    this.loading = true;
    this.progress = 0;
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
      Text('频道资料站')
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
          .darkMode(WebDarkMode.Off)
          .forceDarkAccess(false)
          .onPageBegin((event) => {
            this.loading = true;
            this.progress = Math.max(this.progress, 10);
            hilog.info(0x0000, TAG, 'channel begin %{public}s', event.url);
          })
          .onProgressChange((event) => {
            this.progress = event.newProgress;
            this.loading = event.newProgress < 100;
          })
          .onPageEnd((event) => {
            this.loading = false;
            this.progress = 100;
            hilog.info(0x0000, TAG, 'channel end %{public}s', event.url);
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
            hilog.info(0x0000, TAG, 'channel error code=%{public}d info=%{public}s', code, info);
            this.loading = false;
            this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
          })

        if (this.errorText.length > 0) {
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