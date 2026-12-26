import { promptAction, router } from '@kit.ArkUI';
import { url } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import {
  CHAOXING_LOGIN_URL,
  ChaoxingException,
  ChaoxingFailure,
  ChaoxingService
} from '../services/ChaoxingService';

const TAG: string = 'MyCHU';

function isAllowedLoginUrl(raw: string): boolean {
  try {
    const u = new url.URL(raw);
    const host = u.hostname.toLowerCase();
    return u.protocol === 'https:' && (host === 'chaoxing.com' || host.endsWith('.chaoxing.com'));
  } catch (e) {
    return false;
  }
}

function hostOf(raw: string): string {
  try {
    return new url.URL(raw).hostname.toLowerCase();
  } catch (e) {
    return '';
  }
}

/**
 * 学习通官方登录页：用户在超星官方页面自行输入账号，App 只在本机采集会话 Cookie。
 */
@Entry
@Component
struct ChaoxingLoginPage {
  @State ready: boolean = true;
  @State verifying: boolean = false;
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  private autoAttempted: boolean = false;
  private ctl: webview.WebviewController = new webview.WebviewController();

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 1800 });
  }

  private async verify(silentOnNotReady: boolean): Promise<void> {
    if (this.verifying) {
      return;
    }
    this.verifying = true;
    try {
      const cookies = await ChaoxingService.harvestCookies();
      await ChaoxingService.verifyAndSignIn(cookies);
      hilog.info(0x0000, TAG, 'chaoxing login verified');
      router.back();
    } catch (e) {
      if (e instanceof ChaoxingException) {
        if (!silentOnNotReady || e.kind !== ChaoxingFailure.Authentication) {
          this.toast(e.message);
        }
      } else {
        if (!silentOnNotReady) {
          this.toast('验证登录失败，请稍后重试。');
        }
      }
    } finally {
      this.verifying = false;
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
      Text('登录学习通')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .layoutWeight(1)
      Text(this.verifying ? '验证中…' : '完成')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.verifying ? AppColor.textTertiary : AppColor.seed)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .onClick(() => {
          if (!this.verifying) {
            this.verify(false);
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 12, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  build() {
    Column() {
      this.headerBar()
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.ready) {
          Web({ src: CHAOXING_LOGIN_URL, controller: this.ctl })
            .width('100%')
            .height('100%')
            .backgroundColor(AppColor.card)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .zoomAccess(true)
            .metaViewport(true)
            .mixedMode(MixedMode.All)
            .onLoadIntercept((event) => {
              const target = event.data.getRequestUrl();
              if (isAllowedLoginUrl(target) || target.startsWith('about:') || target.startsWith('data:')) {
                return false;
              }
              if (target.startsWith('http://') || target.startsWith('https://')) {
                this.toast('仅支持在应用内打开学习通官方页面');
              }
              return true;
            })
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              if (hostOf(event.url) !== 'i.chaoxing.com') {
                this.autoAttempted = false;
              }
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'chaoxing login page end host=%{public}s', hostOf(event.url));
              if (hostOf(event.url) === 'i.chaoxing.com' && !this.autoAttempted) {
                this.autoAttempted = true;
                this.verify(true);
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
              this.loading = false;
              this.errorText = `页面加载失败${info.length > 0 ? '：' + info : ''}，请检查网络后重试。`;
            })
        }

        if (this.loading && this.errorText.length === 0) {
          Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(3)
            .color(AppColor.seed)
            .backgroundColor('rgba(10,92,173,0.12)')
        }

        if (this.errorText.length > 0) {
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
                this.errorText = '';
                this.loading = true;
                try {
                  this.ctl.loadUrl(CHAOXING_LOGIN_URL);
                } catch (e) {
                  this.loading = false;
                }
              })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(AppColor.bg)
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