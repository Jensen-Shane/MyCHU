import { AppColor } from './Theme';
import { AppIcons } from './AppIcons';

/** 应用入口贴图：圆角浅蓝底 + 系统 Symbol，视觉对齐原版 FeatureIconTile。 */
@Component
export struct AppSymbolTile {
  @Prop appId: string = '';
  @Prop tileSize: number = 52;

  build() {
    Stack() {
      SymbolGlyph(AppIcons.symbolFor(this.appId))
        .fontSize(this.tileSize * 0.5)
        .fontColor([AppColor.seed])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(this.tileSize)
    .height(this.tileSize)
    .backgroundColor(AppColor.tileBg)
    .borderRadius(this.tileSize * 0.3)
  }
}