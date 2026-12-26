import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { AppColor, AppSize, AppTheme, AppearanceMode } from '../common/Theme';
import { ThemeService } from '../services/ThemeService';

class ThemeOption {
  mode: AppearanceMode = 'system';
  icon: string = '◐';
  title: string = '';
  desc: string = '';

  constructor(mode: AppearanceMode, icon: string, title: string, desc: string) {
    this.mode = mode;
    this.icon = icon;
    this.title = title;
    this.desc = desc;
  }
}

const THEME_OPTIONS: ThemeOption[] = [
  new ThemeOption('system', '◐', '跟随系统', '随手机系统自动切换浅色或深色'),
  new ThemeOption('light', '☀', '浅色', '始终使用明亮配色'),
  new ThemeOption('dark', '☾', '深色', '始终使用深色配色，夜间更舒适')
];

@Entry
@Component
struct ThemeSettingsPage {
  @State mode: AppearanceMode = 'system';
  @State currentDark: boolean = false;
  @StorageLink('appearanceRevision') @Watch('onThemeChanged') appearanceRevision: number = 0;

  aboutToAppear(): void {
    this.mode = ThemeService.loadMode();
    this.currentDark = AppTheme.isDark;
  }

  onThemeChanged(): void {
    this.mode = ThemeService.loadMode();
    this.currentDark = AppTheme.isDark;
  }

  private choose(mode: AppearanceMode): void {
    if (this.mode === mode) {
      return;
    }
    const ctx = getContext(this) as common.UIAbilityContext;
    ThemeService.setMode(ctx, mode);
    this.mode = mode;
    this.currentDark = AppTheme.isDark;
  }

  @Builder
  private optionRow(option: ThemeOption) {
    Row({ space: 12 }) {
      Stack() {
        Text(option.icon)
          .fontSize(20)
          .fontColor(AppColor.seed)
      }
      .width(40)
      .height(40)
      .backgroundColor(AppColor.tileBg)
      .borderRadius(13)

      Column({ space: 2 }) {
        Text(option.title)
          .fontSize(15)
          .fontWeight(this.mode === option.mode ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(AppColor.text)
        Text(option.desc)
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Stack() {
        if (this.mode === option.mode) {
          Text('✓')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
        }
      }
      .width(22)
      .height(22)
      .backgroundColor(this.mode === option.mode ? AppColor.seed : Color.Transparent)
      .border({
        width: this.mode === option.mode ? 0 : 1.5,
        color: AppColor.textTertiary
      })
      .borderRadius(11)
    }
    .width('100%')
    .padding({ top: 11, bottom: 11 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.choose(option.mode);
    })
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(30)
          .fontColor(AppColor.text)
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back();
          })
        Text('外观模式')
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
          .layoutWeight(1)
          .padding({ left: 4 })
        Blank().width(40)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 4 })

      Scroll() {
        Column({ space: AppSize.gap }) {
          // 模式选择
          Column({ space: 2 }) {
            Text('选择应用外观')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .width('100%')
            Text('切换后整个应用会立即刷新，底部悬浮导航栏、卡片和地图浮层同步适配。')
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
              .lineHeight(17)
              .width('100%')
              .margin({ bottom: 4 })
            ForEach(THEME_OPTIONS, (option: ThemeOption, index: number) => {
              this.optionRow(option)
              if (index < THEME_OPTIONS.length - 1) {
                Divider().color(AppColor.divider)
              }
            }, (option: ThemeOption) => option.mode)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          // 效果预览
          Column({ space: 10 }) {
            Text('效果预览')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .width('100%')
            Column({ space: 6 }) {
              Text('MyCHU · 渭水校区')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppColor.text)
              Text(this.currentDark ? '当前为深色外观：深色背景搭配浅色文字，降低夜间亮度刺激。' : '当前为浅色外观：暖白背景搭配深色文字，白天阅读清晰。')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .lineHeight(18)
              Row({ space: 8 }) {
                Text('主按钮')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Color.White)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .backgroundColor(AppColor.seed)
                  .borderRadius(14)
                Text('次要按钮')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColor.seed)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .backgroundColor(AppColor.brandLight)
                  .borderRadius(14)
              }
              .margin({ top: 4 })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(14)
            .backgroundColor(AppColor.bg)
            .borderRadius(AppSize.cardRadiusSmall)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          Text('课表的配色、背景图片和课程块样式不随深浅模式改变，可继续在「我的 → 课表外观」中单独调整。')
            .fontSize(12)
            .fontColor(AppColor.textTertiary)
            .lineHeight(18)
            .width('100%')
            .padding({ left: 4, right: 4 })

          Blank().height(28)
        }
        .width('100%')
        .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding, top: 6 })
      }
      .layoutWeight(1)
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}