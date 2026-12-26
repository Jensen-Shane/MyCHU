import { promptAction } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { AppSymbolTile } from '../common/AppSymbolTile';
import { AppLauncher } from '../common/AppLauncher';
import { AppItem, Catalog } from '../model/Catalog';

@Component
export struct AppsView {
  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 1800 });
  }

  private appsOf(category: string): AppItem[] {
    const out: AppItem[] = [];
    for (const item of Catalog.all()) {
      if (item.category === category) {
        out.push(item);
      }
    }
    return out;
  }

  @Builder
  private section(title: string, category: string) {
    Column({ space: 10 }) {
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.appsOf(category), (item: AppItem) => {
          Column({ space: 7 }) {
            AppSymbolTile({ appId: item.id, tileSize: 52 })
            Text(item.name)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (!item.ready) {
              Text('建设中')
                .fontSize(9)
                .fontColor(AppColor.textTertiary)
            } else {
              Text(' ')
                .fontSize(9)
            }
          }
          .width('25%')
          .alignItems(HorizontalAlign.Center)
          .padding({ top: 8, bottom: 8 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
          .onClick(() => {
            if (AppLauncher.open(item.id)) {
              return;
            }
            this.toast(`${item.name}：${item.desc}（建设中）`);
          })
        }, (item: AppItem) => item.id)
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
  }

  build() {
    Scroll() {
      Column({ space: AppSize.gap }) {
        Text('全部应用')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
          .width('100%')
          .padding({ top: 12 })

        this.section('教务学习', Catalog.categoryStudy)
        this.section('生活服务', Catalog.categoryLife)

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