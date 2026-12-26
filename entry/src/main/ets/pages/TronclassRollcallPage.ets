import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { webview } from '@kit.ArkWeb';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  CourseOnlineAuthError,
  CourseOnlineService
} from '../services/CourseOnlineService';
import {
  decodeRollcallQr,
  RollcallException,
  RollcallFailure,
  RollcallQrResult,
  RollcallType,
  rollcallTypeLabel,
  TronclassRollcall,
  TronclassRollcallService
} from '../services/TronclassRollcallService';

const TAG: string = 'MyCHU';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';

/**
 * 对齐原版 TronclassRollcallPage：
 * 原生请求 /api/radar/rollcalls 获取进行中的点名，支持 4 位签到码应答、扫码应答；
 * 若畅课会话缺失，则用隐藏 WebView 走统一身份 CAS 后重试。
 */
@Entry
@Component
struct TronclassRollcallPage {
  @State loading: boolean = true;
  @State errorText: string = '';
  @State items: TronclassRollcall[] = [];
  @State selectedId: string = '';
  @State code: string = '';
  @State message: string = '';
  @State success: boolean = false;
  @State ended: boolean = false;
  @State working: boolean = false;
  @State webActive: boolean = false;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private loginUrl: string = CourseOnlineService.loginUrl();
  private bootstrapHandled: boolean = false;
  private authRetried: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    if (CourseOnlineService.hasSession()) {
      this.loadActive();
    } else {
      this.startBootstrap();
    }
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
        this.ctl.loadUrl(this.loginUrl);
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
        this.ctl.loadUrl(this.loginUrl);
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
    hilog.info(0x0000, TAG, 'rollcall cas end %{public}s', this.safeUrl(url));
    if (url.indexOf('://ids.chd.edu.cn') >= 0 || url.indexOf('://identity.chd.edu.cn') >= 0) {
      this.recoverBootstrapAuth();
      return;
    }
    if (this.bootstrapHandled) {
      return;
    }
    if (url.indexOf('://course-online.chd.edu.cn') < 0) {
      return;
    }
    let cookie = '';
    try {
      cookie = webview.WebCookieManager.fetchCookieSync('https://course-online.chd.edu.cn');
    } catch (e) {
      hilog.info(0x0000, TAG, 'rollcall cas cookie read err %{public}s', JSON.stringify(e));
    }
    if (!CourseOnlineService.importCookies(cookie)) {
      hilog.info(0x0000, TAG, 'rollcall cas cookie not ready len=%{public}d', cookie.length);
      return;
    }
    this.bootstrapHandled = true;
    this.authGuard.markHealthy();
    hilog.info(0x0000, TAG, 'rollcall cas ok cookieLen=%{public}d', cookie.length);
    this.loadActive();
  }

  private async loadActive(): Promise<void> {
    this.loading = true;
    this.errorText = '';
    try {
      const result = await TronclassRollcallService.fetchActive();
      this.items = result;
      if (result.length === 1) {
        this.selectedId = result[0].id;
      } else if (this.selectedId.length > 0 && !this.hasItem(this.selectedId)) {
        this.selectedId = '';
      }
      this.loading = false;
      this.authRetried = false;
      hilog.info(0x0000, TAG, 'rollcall active count=%{public}d', result.length);
    } catch (e) {
      this.loading = false;
      let failure = RollcallFailure.Network;
      if (e instanceof RollcallException) {
        failure = (e as RollcallException).failure;
        this.errorText = (e as RollcallException).message;
      } else {
        this.errorText = '签到暂时无法更新，请稍后重试。';
      }
      if (failure === RollcallFailure.Authentication || e instanceof CourseOnlineAuthError) {
        if (!this.authRetried) {
          this.authRetried = true;
          hilog.info(0x0000, TAG, 'rollcall auth retry');
          this.startBootstrap();
          return;
        }
        this.errorText = '畅课登录已失效，请重新登录后再操作。';
      }
      hilog.info(0x0000, TAG, 'rollcall load failed %{public}s', this.errorText);
    }
  }

  private refresh(): void {
    if (this.loading || this.working) {
      return;
    }
    this.success = false;
    this.ended = false;
    this.message = '';
    if (CourseOnlineService.hasSession()) {
      this.loadActive();
    } else {
      this.startBootstrap();
    }
  }

  private hasItem(id: string): boolean {
    for (const item of this.items) {
      if (item.id === id) {
        return true;
      }
    }
    return false;
  }

  private selectedItem(): TronclassRollcall | undefined {
    for (const item of this.items) {
      if (item.id === this.selectedId) {
        return item;
      }
    }
    return undefined;
  }

  private selectedTitle(): string {
    const item = this.selectedItem();
    if (item === undefined || item.courseTitle.length === 0) {
      return '课程点名';
    }
    return item.courseTitle;
  }

  private selectedType(): RollcallType {
    const item = this.selectedItem();
    return item === undefined ? RollcallType.Unknown : item.type;
  }

  private selectedTypeLabel(): string {
    return rollcallTypeLabel(this.selectedType());
  }

  private choose(item: TronclassRollcall): void {
    if (this.working) {
      return;
    }
    this.selectedId = item.id;
    this.code = '';
    this.message = '';
    this.success = false;
    this.ended = false;
  }

  private resetSelection(): void {
    if (this.working) {
      return;
    }
    this.selectedId = '';
    this.code = '';
    this.message = '';
    this.success = false;
    this.ended = false;
  }

  private removeItem(id: string): void {
    const next: TronclassRollcall[] = [];
    for (const item of this.items) {
      if (item.id !== id) {
        next.push(item);
      }
    }
    this.items = next;
  }

  private async submit(item: TronclassRollcall): Promise<void> {
    if (this.working || this.success || this.ended) {
      return;
    }
    if (item.type === RollcallType.Number && !/^[0-9]{4}$/.test(this.code)) {
      this.message = '请输入 4 位数字签到码。';
      return;
    }
    this.working = true;
    this.message = '';
    this.errorText = '';
    this.success = false;
    this.ended = false;
    try {
      await TronclassRollcallService.answerNumber(item, this.code);
      this.removeItem(item.id);
      this.code = '';
      this.success = true;
      this.message = '应答成功';
      hilog.info(0x0000, TAG, 'rollcall answer ok id=%{public}s', item.id);
    } catch (e) {
      if (e instanceof RollcallException) {
        const ex = e as RollcallException;
        this.message = ex.message;
        this.ended = ex.failure === RollcallFailure.Ended;
        if (this.ended) {
          this.removeItem(item.id);
        }
        hilog.info(0x0000, TAG, 'rollcall answer failed failure=%{public}s', ex.failure);
      } else {
        this.message = '应答结果待确认，请刷新签到状态后查看。';
        hilog.info(0x0000, TAG, 'rollcall answer unknown error');
      }
    }
    this.working = false;
  }

  private async scan(item: TronclassRollcall): Promise<void> {
    if (this.working) {
      return;
    }
    this.working = true;
    this.message = '';
    this.errorText = '';
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const ctx = getContext(this) as common.Context;
      const result = await scanBarcode.startScanForResult(ctx, options);
      this.working = false;
      if (result.originalValue.length === 0) {
        this.message = '二维码无法识别，请重新扫描。';
        return;
      }
      const decoded: RollcallQrResult = decodeRollcallQr(result.originalValue, item);
      if (!decoded.ok) {
        this.message = decoded.message;
        hilog.info(0x0000, TAG, 'rollcall qr decode rejected');
        return;
      }
      this.working = true;
      try {
        await TronclassRollcallService.answerQr(item, decoded.data);
        this.removeItem(item.id);
        this.success = true;
        this.message = '应答成功';
        hilog.info(0x0000, TAG, 'rollcall qr answer ok id=%{public}s', item.id);
      } catch (e2) {
        if (e2 instanceof RollcallException) {
          const ex = e2 as RollcallException;
          this.message = ex.message;
          this.ended = ex.failure === RollcallFailure.Ended;
          if (this.ended) {
            this.removeItem(item.id);
          }
          hilog.info(0x0000, TAG, 'rollcall qr answer failed failure=%{public}s', ex.failure);
        } else {
          this.message = '应答结果待确认，请刷新签到状态后查看。';
        }
      }
      this.working = false;
    } catch (e) {
      this.working = false;
      const err = e as BusinessError;
      if (err !== undefined && err !== null && err.code === 1000500002) {
        hilog.info(0x0000, TAG, 'rollcall scan canceled');
        return;
      }
      hilog.info(0x0000, TAG, 'rollcall scan error %{public}s', JSON.stringify(e));
      this.message = '扫码暂时无法使用，请重试。';
    }
  }

  private openTronclassHint(): void {
    try {
      promptAction.showToast({ message: '请手动打开畅课 App 完成点名。' });
    } catch (e) {
      hilog.info(0x0000, TAG, 'rollcall toast err %{public}s', JSON.stringify(e));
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
      Text('畅课签到')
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
        .opacity(this.loading || this.working ? 0.5 : 1)
        .onClick(() => {
          this.refresh();
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private errorBlock() {
    Column({ space: 10 }) {
      Text(this.errorText)
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(21)
      Button('重新加载')
        .fontSize(14)
        .height(38)
        .backgroundColor(AppColor.seed)
        .fontColor(Color.White)
        .onClick(() => {
          this.authRetried = false;
          if (CourseOnlineService.hasSession()) {
            this.loadActive();
          } else {
            this.startBootstrap();
          }
        })
    }
    .width('100%')
    .padding({ top: 18, bottom: 12 })
  }

  @Builder
  private resultBlock() {
    Column({ space: 14 }) {
      Text(this.success ? '✓' : '⏱')
        .fontSize(46)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.success ? '#2E7D32' : AppColor.warning)
      Text(this.message)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .textAlign(TextAlign.Center)
      if (this.items.length > 0) {
        Text('查看其他点名')
          .fontSize(14)
          .fontColor(AppColor.seed)
          .padding({ top: 4, bottom: 4, left: 10, right: 10 })
          .onClick(() => {
            this.resetSelection();
          })
      }
    }
    .width('100%')
    .padding({ top: 46, bottom: 20 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private selectedBlock() {
    Column({ space: 12 }) {
      Text(this.selectedTitle())
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .width('100%')
      Text(this.selectedTypeLabel())
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
        .width('100%')

      if (this.selectedType() === RollcallType.Number) {
        Text('签到码')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
          .width('100%')
          .margin({ top: 8 })
        TextInput({ placeholder: '输入 4 位签到码', text: this.code })
          .type(InputType.Number)
          .maxLength(4)
          .width(220)
          .height(64)
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .textAlign(TextAlign.Center)
          .letterSpacing(10)
          .fontColor(AppColor.text)
          .backgroundColor(AppColor.card)
          .borderRadius(12)
          .border({ width: 1, color: AppColor.divider })
          .enabled(!this.working)
          .onChange((value: string) => {
            const digits = value.replace(/[^0-9]/g, '').substring(0, 4);
            if (digits !== this.code) {
              this.code = digits;
            }
          })
          .onSubmit(() => {
            const item = this.selectedItem();
            if (item !== undefined && !this.working && /^[0-9]{4}$/.test(this.code)) {
              this.submit(item as TronclassRollcall);
            }
          })
        Button('应答点名')
          .fontSize(16)
          .height(44)
          .width(220)
          .backgroundColor(AppColor.seed)
          .fontColor(Color.White)
          .enabled(!this.working && /^[0-9]{4}$/.test(this.code))
          .opacity(!this.working && /^[0-9]{4}$/.test(this.code) ? 1 : 0.45)
          .onClick(() => {
            const item = this.selectedItem();
            if (item !== undefined) {
              this.submit(item as TronclassRollcall);
            }
          })
      } else if (this.selectedType() === RollcallType.Qr) {
        Button('扫一扫')
          .fontSize(16)
          .height(44)
          .width(220)
          .backgroundColor(AppColor.seed)
          .fontColor(Color.White)
          .enabled(!this.working)
          .onClick(() => {
            const item = this.selectedItem();
            if (item !== undefined) {
              this.scan(item as TronclassRollcall);
            }
          })
      } else {
        Button('打开畅课 App')
          .fontSize(16)
          .height(44)
          .width(220)
          .backgroundColor(AppColor.seed)
          .fontColor(Color.White)
          .enabled(!this.working)
          .onClick(() => {
            this.openTronclassHint();
          })
      }

      if (this.working) {
        LoadingProgress()
          .width(32)
          .height(32)
          .color(AppColor.seed)
      }

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(14)
          .fontColor(AppColor.warning)
          .textAlign(TextAlign.Center)
          .lineHeight(21)
      }

      if (this.items.length > 1) {
        Text('选择其他点名')
          .fontSize(14)
          .fontColor(AppColor.seed)
          .padding({ top: 8, bottom: 4, left: 10, right: 10 })
          .onClick(() => {
            this.resetSelection();
          })
      }
    }
    .width('100%')
    .padding({ top: 18 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private emptyBlock() {
    Column({ space: 10 }) {
      Text('暂无待应答点名')
        .fontSize(16)
        .fontColor(AppColor.textSecondary)
      Text('当前没有进行中的课堂点名，可稍后点击右上角刷新。')
        .fontSize(13)
        .fontColor(AppColor.textTertiary)
        .textAlign(TextAlign.Center)
        .lineHeight(19)
    }
    .width('100%')
    .padding({ top: 60, left: 20, right: 20 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private itemRow(item: TronclassRollcall) {
    Row() {
      Column({ space: 5 }) {
        Text(item.courseTitle.length > 0 ? item.courseTitle : '课程点名')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(rollcallTypeLabel(item.type))
          .fontSize(13)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text('›')
        .fontSize(24)
        .fontColor(AppColor.textTertiary)
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 14, bottom: 14 })
    .backgroundColor(AppColor.card)
    .borderRadius(14)
    .onClick(() => {
      this.choose(item);
    })
  }

  build() {
    Column() {
      this.headerBar()
      Stack({ alignContent: Alignment.TopStart }) {
        Scroll() {
          Column() {
            if (this.loading) {
              Progress({ value: 40, total: 100, type: ProgressType.Linear })
                .width('100%')
                .height(3)
                .color(AppColor.seed)
                .backgroundColor('rgba(10,92,173,0.12)')
                .margin({ top: 2, bottom: 10 })
            }

            if (this.errorText.length > 0) {
              this.errorBlock()
            }

            if (this.success || this.ended) {
              this.resultBlock()
            } else if (this.selectedId.length > 0) {
              this.selectedBlock()
            } else if (this.items.length > 0) {
              Column({ space: 8 }) {
                ForEach(this.items, (item: TronclassRollcall) => {
                  this.itemRow(item)
                }, (item: TronclassRollcall) => item.id)
              }
              .width('100%')
              .margin({ top: 12 })
            } else if (!this.loading && this.errorText.length === 0) {
              this.emptyBlock()
            }
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 16, bottom: 24 })
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        // 仅在畅课会话缺失/失效时挂载：带统一身份 Cookie 走 CAS 拿畅课会话。
        if (this.webActive) {
          Web({ src: this.loginUrl, controller: this.ctl })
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
              hilog.info(0x0000, TAG, 'rollcall cas error code=%{public}d', code);
              if (!this.bootstrapHandled && this.loading) {
                this.loading = false;
                this.errorText = '统一身份会话建立失败，请检查网络后重试。';
              }
            })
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