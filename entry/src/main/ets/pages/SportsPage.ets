import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';

const TAG: string = 'MyCHU';
const SPORTS_URL: string = 'https://stuh5.chd.edu.cn/';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 对齐原版 SportsPage 的 document-start 脚本：
 * - 在 stuh5 首次文档中清理迁移前的旧令牌缓存（仅清理一次）；
 * - 在统一身份 OAuth2 授权页自动点击与长大体育匹配的授权表单（form.oauth-form-h5）。
 */
const SPORTS_BOOTSTRAP_SCRIPT: string = `(() => {
    const hostname = location.hostname.toLowerCase();
    if (hostname === 'ids.chd.edu.cn' || hostname === 'identity.chd.edu.cn') {
      let authorizationTriggered = false;
      const isVisible = (element) => {
        if (!element || element.disabled) return false;
        const style = window.getComputedStyle(element);
        return style.display !== 'none' &&
          style.visibility !== 'hidden' &&
          element.getClientRects().length > 0;
      };
      const tryAuthorize = () => {
        if (authorizationTriggered) return;
        const form = document.querySelector('form.oauth-form-h5');
        if (!form || String(form.method).toLowerCase() !== 'post') return;
        try {
          const action = new URL(form.action, location.href);
          const redirect = new URL(action.searchParams.get('redirect_uri'));
          if (action.protocol !== 'https:' ||
              action.hostname !== hostname ||
              action.pathname !== '/authserver/oauth2.0/authorize' ||
              action.searchParams.get('client_id') !== '1503432086291156992' ||
              redirect.protocol !== 'https:' ||
              redirect.host !== 'stuh5.chd.edu.cn' ||
              redirect.pathname !== '/' ||
              redirect.hash.split('?')[0] !== '#/pages/oauth/callback') return;
        } catch (_) { return; }
        const candidate = form.querySelector('input.oauth-btn[type="submit"]');
        if (!isVisible(candidate)) return;
        authorizationTriggered = true;
        try {
          candidate.click();
        } catch (_) {
          authorizationTriggered = false;
        }
      };
      window.setInterval(tryAuthorize, 100);
      tryAuthorize();
      return;
    }
    if (hostname !== 'stuh5.chd.edu.cn') return;
    const marker = '__mychu_sports_unified_auth_v1__';
    const oauthLandingMarker = '__mychu_sports_oauth_landing_v1__';
    let oauthLandingRequested = false;
    const storageRemove = (storage, key) => {
      try { storage.removeItem(key); } catch (_) {}
    };
    const storageGet = (storage, key) => {
      try { return storage.getItem(key); } catch (_) { return null; }
    };
    const storageSet = (storage, key, value) => {
      try { storage.setItem(key, value); } catch (_) {}
    };
    const routePath = () => (location.hash || '').split('?')[0];
    const clearOAuthLandingMarkers = () => {
      storageRemove(localStorage, oauthLandingMarker);
      storageRemove(sessionStorage, oauthLandingMarker);
    };
    const clearLegacyStorage = () => {
      try {
        localStorage.removeItem('ACCESS_TOKEN');
        localStorage.removeItem('REFRESH_TOKEN');
        localStorage.removeItem('tenantId');
        localStorage.removeItem('storage_data');
        for (const key of Object.keys(localStorage)) {
          if (key.startsWith('vuex_')) localStorage.removeItem(key);
        }
        clearOAuthLandingMarkers();
      } catch (_) {}
    };
    try {
      const cleanupDone = storageGet(sessionStorage, marker) === '1' ||
        storageGet(localStorage, marker) === '1';
      if (!cleanupDone) {
        clearLegacyStorage();
        storageSet(marker, '1');
        storageSet(sessionStorage, marker, '1');
      }
    } catch (_) {}
    const maybeLandOnExistingSession = () => {
      const path = routePath();
      if (path !== '#/' && path !== '#/pages/index') return;
      if (storageGet(localStorage, oauthLandingMarker) !== 'completed') return;
      try {
        document.documentElement.dataset.mychuAuthenticationReady = '1';
      } catch (_) {}
    };
    const installOAuthLanding = () => {
      if (typeof window.uni?.switchTab !== 'function' ||
          window.__mychuSportsOAuthLandingInstalled) return;
      const originalSwitchTab = window.uni.switchTab;
      window.uni.switchTab = function (options) {
        const requestedRoute = String(options?.url || '').split('?')[0];
        const isOAuthCallback = routePath() === '#/pages/oauth/callback';
        const callbackSucceeded = !!document.querySelector('.status-success');
        if (!isOAuthCallback || requestedRoute !== '/pages/index' ||
            !callbackSucceeded || oauthLandingRequested) {
          return originalSwitchTab.apply(this, arguments);
        }
        oauthLandingRequested = true;
        storageSet(localStorage, oauthLandingMarker, 'completed');
        storageSet(sessionStorage, oauthLandingMarker, 'completed');
        try {
          document.documentElement.dataset.mychuAuthenticationReady = '1';
        } catch (_) {}
        return originalSwitchTab.apply(this, arguments);
      };
      window.__mychuSportsOAuthLandingInstalled = true;
    };
    const tick = () => {
      maybeLandOnExistingSession();
      installOAuthLanding();
    };
    window.addEventListener('hashchange', tick);
    window.setInterval(tick, 200);
    tick();
})();`;

@Entry
@Component
struct SportsPage {
  @State loading: boolean = true;
  @State progress: number = 0;
  @State errorText: string = '';
  @State authStage: string = '正在完成统一身份授权…';
  private ctl: webview.WebviewController = new webview.WebviewController();
  private restored: boolean = false;
  private authExpired: boolean = false;
  private loadStarted: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.bootstrap();
  }

  private async bootstrap(): Promise<void> {
    this.restored = false;
    this.loading = true;
    this.progress = 0;
    this.errorText = '';
    this.authExpired = false;
    this.authGuard.reset();
    const res = await AuthService.ensureWebSession();
    if (!res.ok) {
      this.loading = false;
      this.authExpired = true;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
      return;
    }
    this.restored = true;
    this.loadStarted = true;
    hilog.info(0x0000, TAG, 'sports open %{public}s', SPORTS_URL);
  }

  private async reload(): Promise<void> {
    this.errorText = '';
    this.authExpired = false;
    this.loading = true;
    this.progress = 0;
    this.authGuard.reset();
    const res = await AuthService.ensureWebSession();
    if (!res.ok) {
      this.loading = false;
      this.authExpired = true;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
      return;
    }
    this.restored = true;
    if (this.loadStarted) {
      try {
        this.ctl.refresh();
        return;
      } catch (e) {
        // 控制器异常时重新加载入口
      }
    }
    try {
      this.ctl.loadUrl(SPORTS_URL);
      this.loadStarted = true;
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
      this.authExpired = false;
      this.loading = true;
      this.loadStarted = true;
      try {
        this.ctl.loadUrl(SPORTS_URL);
      } catch (e) {
        this.loading = false;
        this.errorText = '页面打开失败，请返回后重试。';
      }
    });
    if (!res.ok) {
      this.loading = false;
      this.authExpired = true;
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
      Text('长大体育')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('统一身份')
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
          Web({ src: SPORTS_URL, controller: this.ctl })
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
                script: SPORTS_BOOTSTRAP_SCRIPT,
                scriptRules: ['*']
              }
            ])
            .onPageBegin((event) => {
              this.loading = true;
              this.progress = Math.max(this.progress, 10);
              hilog.info(0x0000, TAG, 'sports begin %{public}s', event.url);
            })
            .onProgressChange((event) => {
              this.progress = event.newProgress;
              this.loading = event.newProgress < 100;
            })
            .onPageEnd((event) => {
              this.loading = false;
              this.progress = 100;
              hilog.info(0x0000, TAG, 'sports end %{public}s', event.url);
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
              hilog.info(0x0000, TAG, 'sports error code=%{public}d info=%{public}s', code, info);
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