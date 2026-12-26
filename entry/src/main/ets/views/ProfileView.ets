import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { CacheService } from '../services/CacheService';
import { ScheduleAppearanceStore } from '../services/ScheduleAppearanceStore';
import { CourseReminderService, CourseReminderSettings } from '../services/CourseReminderService';
import { ThemeService } from '../services/ThemeService';

@Component
export struct ProfileView {
  @StorageLink('isLoggedIn') isLoggedIn: boolean = false;
  @StorageLink('scheduleAppearanceRevision') @Watch('onAppearanceChanged') appearanceRevision: number = 0;
  @StorageLink('appearanceRevision') @Watch('onThemeChanged') themeRevision: number = 0;
  @StorageLink('courseReminderRevision') @Watch('onReminderChanged') reminderRevision: number = 0;
  @State appearanceSummary: string = '课表配色、背景与显示设置';
  @State themeSummary: string = '跟随系统';
  @State reminderSummary: string = '默认提前 20 分钟';

  aboutToAppear(): void {
    this.refreshAppearanceSummary();
    this.refreshThemeSummary();
    this.refreshReminderSummary();
  }

  private onAppearanceChanged(): void {
    this.refreshAppearanceSummary();
  }

  private onThemeChanged(): void {
    this.refreshThemeSummary();
  }

  private refreshThemeSummary(): void {
    this.themeSummary = ThemeService.summaryText();
  }

  private onReminderChanged(): void {
    this.refreshReminderSummary();
  }

  private refreshAppearanceSummary(): void {
    const appearance = ScheduleAppearanceStore.load();
    this.appearanceSummary = `${appearance.paletteLabel()} · 配色、背景与显示`;
  }

  private refreshReminderSummary(): void {
    const settings: CourseReminderSettings = CourseReminderService.loadSettings();
    if (settings.enabled) {
      this.reminderSummary = `已开启 · 课前 ${settings.advance} 分钟提醒`;
    } else {
      this.reminderSummary = '已关闭';
    }
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 1800 });
  }

  private async performLogout(): Promise<void> {
    await AuthService.logout();
    this.isLoggedIn = false;
    AppStorage.setOrCreate('isLoggedIn', false);
    this.toast('已退出登录');
  }

  private confirmClearCache(): void {
    AlertDialog.show({
      title: '清理临时缓存',
      message: '将清除成绩、通知、校历和空教室位置等临时缓存，下次进入对应页面时会重新获取；登录状态、课表和外观设置会保留。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清理',
        fontColor: AppColor.error,
        action: () => {
          CacheService.clearTemporaryCaches();
          this.toast('已清理临时缓存，登录与课表已保留');
        }
      }
    });
  }

  @Builder
  private menuItem(symbol: Resource, title: string, subtitle: string, onTap: () => void) {
    Row({ space: 12 }) {
      Stack() {
        SymbolGlyph(symbol)
          .fontSize(19)
          .fontColor([AppColor.seed])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(36)
      .height(36)
      .backgroundColor(AppColor.tileBg)
      .borderRadius(12)
      Column({ space: 2 }) {
        Text(title)
          .fontSize(15)
          .fontColor(AppColor.text)
        Text(subtitle)
          .fontSize(12)
          .fontColor(AppColor.textTertiary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('›')
        .fontSize(20)
        .fontColor(AppColor.textTertiary)
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(onTap)
  }

  build() {
    Scroll() {
      Column({ space: AppSize.gap }) {
        // 账号卡片
        Row({ space: 14 }) {
          Text(this.isLoggedIn ? AuthService.displayName().substring(0, 1) : '?')
            .fontSize(24)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .width(56)
            .height(56)
            .textAlign(TextAlign.Center)
            .backgroundColor(AppColor.seed)
            .borderRadius(28)
          Column({ space: 4 }) {
            Text(this.isLoggedIn ? AuthService.displayName() : '尚未登录')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
            Text(this.isLoggedIn
              ? `学号 ${AuthService.uid()}${AuthService.identity().length > 0 ? ' · ' + AuthService.identity() : ''}`
              : '登录统一身份认证以同步课表、成绩等数据')
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (!this.isLoggedIn) {
            Button('登录')
              .fontSize(14)
              .height(36)
              .backgroundColor(AppColor.seed)
              .onClick(() => {
                router.pushUrl({ url: 'pages/LoginPage' });
              })
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(AppColor.card)
        .borderRadius(AppSize.cardRadius)
        .margin({ top: 12 })

        if (this.isLoggedIn) {
          Button('退出登录')
            .fontSize(14)
            .fontColor(AppColor.error)
            .backgroundColor(AppColor.card)
            .borderRadius(AppSize.cardRadius)
            .width('100%')
            .height(48)
            .onClick(() => {
              AlertDialog.show({
                title: '退出登录',
                message: '退出后需要重新通过学校统一身份认证登录，确定退出吗？',
                primaryButton: {
                  value: '取消',
                  action: () => {
                  }
                },
                secondaryButton: {
                  value: '退出',
                  fontColor: AppColor.error,
                  action: () => {
                    this.performLogout();
                  }
                }
              });
            })
        }

        Column() {
          this.menuItem($r('sys.symbol.square_grid_2x2'), '界面自定义', '自定义底部导航栏与首页常用功能', () => {
            router.pushUrl({ url: 'pages/PersonalizePage' });
          })
          Divider().color(AppColor.divider)
          this.menuItem($r('sys.symbol.brush'), '外观模式', this.themeSummary, () => {
            router.pushUrl({ url: 'pages/ThemeSettingsPage' });
          })
          Divider().color(AppColor.divider)
          this.menuItem($r('sys.symbol.calendar'), '课表外观', this.appearanceSummary, () => {
            router.pushUrl({ url: 'pages/ScheduleAppearancePage' });
          })
          Divider().color(AppColor.divider)
          this.menuItem($r('sys.symbol.bell'), '课前提醒', this.reminderSummary, () => {
            router.pushUrl({ url: 'pages/ReminderSettingsPage' });
          })
          Divider().color(AppColor.divider)
          this.menuItem($r('sys.symbol.map'), '校区设置', '渭水校区（自用版仅支持此校区）', () => {
            this.toast('自用版固定为渭水校区');
          })
          Divider().color(AppColor.divider)
          this.menuItem($r('sys.symbol.info_circle'), '关于 MyCHU', '非官方鸿蒙原生重制版 · v0.1.3', () => {
            router.pushUrl({ url: 'pages/AboutPage' });
          })
          Divider().color(AppColor.divider)
          this.menuItem($r('sys.symbol.trash'), '清理缓存', '清除成绩、通知、校历等临时缓存', () => {
            this.confirmClearCache();
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .backgroundColor(AppColor.card)
        .borderRadius(AppSize.cardRadius)

        Text('MyCHU 鸿蒙原生版 · 仅供个人自用 · 保留原项目 MPL 2.0 协议与署名')
          .fontSize(11)
          .fontColor(AppColor.textTertiary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 8 })

        Blank().height(112)
      }
      .width('100%')
      .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}