import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { AppIcons } from '../common/AppIcons';
import { AppSymbolTile } from '../common/AppSymbolTile';
import { AppItem, Catalog } from '../model/Catalog';
import {
  MAX_HOME_SHORTCUTS,
  NavTabInfo,
  NavTabSetting
} from '../model/Personalization';
import { PersonalizationStore } from '../services/PersonalizationStore';

@Entry
@Component
struct PersonalizePage {
  @State navTabs: NavTabSetting[] = [];
  @State shortcuts: string[] = [];

  aboutToAppear(): void {
    this.navTabs = PersonalizationStore.loadNavTabs();
    this.shortcuts = PersonalizationStore.loadShortcuts();
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 1800 });
  }

  private metaFor(id: string): NavTabInfo {
    const info = PersonalizationStore.findInfo(id);
    if (info !== null) {
      return info;
    }
    return new NavTabInfo(id, id, false);
  }

  private copyNavTabs(source: NavTabSetting[]): NavTabSetting[] {
    const out: NavTabSetting[] = [];
    for (const tab of source) {
      out.push(new NavTabSetting(tab.id, tab.visible));
    }
    return out;
  }

  private visibleNavTabs(): NavTabSetting[] {
    const out: NavTabSetting[] = [];
    for (const tab of this.navTabs) {
      if (tab.visible) {
        out.push(tab);
      }
    }
    return out;
  }

  private toggleTab(index: number, on: boolean): void {
    if (index < 0 || index >= this.navTabs.length) {
      return;
    }
    const next = this.copyNavTabs(this.navTabs);
    const info = this.metaFor(next[index].id);
    next[index].visible = info.fixed ? true : on;
    this.navTabs = next;
    PersonalizationStore.saveNavTabs(next);
  }

  private moveTab(index: number, delta: number): void {
    const target = index + delta;
    if (index < 0 || index >= this.navTabs.length || target < 0 || target >= this.navTabs.length) {
      return;
    }
    const next = this.copyNavTabs(this.navTabs);
    const temp = next[index];
    next[index] = next[target];
    next[target] = temp;
    this.navTabs = next;
    PersonalizationStore.saveNavTabs(next);
  }

  private resetNavTabs(): void {
    this.navTabs = PersonalizationStore.resetNavTabs();
    this.toast('已恢复默认导航栏');
  }

  private selectedApps(): AppItem[] {
    const all = Catalog.all();
    const out: AppItem[] = [];
    for (const id of this.shortcuts) {
      for (const item of all) {
        if (item.id === id && item.ready) {
          out.push(item);
          break;
        }
      }
    }
    return out;
  }

  private availableApps(): AppItem[] {
    const out: AppItem[] = [];
    for (const item of Catalog.all()) {
      if (!item.ready) {
        continue;
      }
      let selected = false;
      for (const id of this.shortcuts) {
        if (id === item.id) {
          selected = true;
          break;
        }
      }
      if (!selected) {
        out.push(item);
      }
    }
    return out;
  }

  private addShortcut(id: string): void {
    if (this.shortcuts.length >= MAX_HOME_SHORTCUTS) {
      this.toast(`最多显示 ${MAX_HOME_SHORTCUTS} 个常用功能`);
      return;
    }
    for (const existing of this.shortcuts) {
      if (existing === id) {
        return;
      }
    }
    const next: string[] = [];
    for (const existing of this.shortcuts) {
      next.push(existing);
    }
    next.push(id);
    this.shortcuts = PersonalizationStore.saveShortcuts(next);
  }

  private removeShortcut(id: string): void {
    const next: string[] = [];
    for (const existing of this.shortcuts) {
      if (existing !== id) {
        next.push(existing);
      }
    }
    this.shortcuts = PersonalizationStore.saveShortcuts(next);
    if (this.shortcuts.length === 0) {
      this.toast('已移除全部常用功能，首页将隐藏该模块');
    }
  }

  private moveShortcut(index: number, delta: number): void {
    const target = index + delta;
    if (index < 0 || index >= this.shortcuts.length || target < 0 || target >= this.shortcuts.length) {
      return;
    }
    const next: string[] = [];
    for (const id of this.shortcuts) {
      next.push(id);
    }
    const temp = next[index];
    next[index] = next[target];
    next[target] = temp;
    this.shortcuts = PersonalizationStore.saveShortcuts(next);
  }

  private resetShortcuts(): void {
    this.shortcuts = PersonalizationStore.resetShortcuts();
    this.toast('已恢复默认常用功能');
  }

  @Builder
  private sectionHeader(title: string, subtitle: string) {
    Column({ space: 4 }) {
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
      Text(subtitle)
        .fontSize(12)
        .fontColor(AppColor.textSecondary)
        .lineHeight(17)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private navRow(item: NavTabSetting, index: number) {
    Row({ space: 10 }) {
      Stack() {
        SymbolGlyph(AppIcons.tabSymbolById(item.id, false))
          .fontSize(18)
          .fontColor([AppColor.seed])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(34)
      .height(34)
      .backgroundColor(AppColor.tileBg)
      .borderRadius(11)

      Text(this.metaFor(item.id).label)
        .fontSize(15)
        .fontColor(AppColor.text)
      if (this.metaFor(item.id).fixed) {
        Text('固定')
          .fontSize(10)
          .fontColor(AppColor.textSecondary)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .backgroundColor(AppColor.surfaceVariant)
          .borderRadius(8)
      }
      Blank()
      if (!this.metaFor(item.id).fixed) {
        Toggle({ type: ToggleType.Checkbox, isOn: item.visible })
          .selectedColor(AppColor.seed)
          .width(24)
          .height(24)
          .onChange((isOn: boolean) => {
            this.toggleTab(index, isOn);
          })
      }
      Text('↑')
        .fontSize(16)
        .fontColor(AppColor.textSecondary)
        .width(32)
        .height(32)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(16)
        .opacity(index === 0 ? 0.3 : 1)
        .onClick(() => {
          this.moveTab(index, -1);
        })
      Text('↓')
        .fontSize(16)
        .fontColor(AppColor.textSecondary)
        .width(32)
        .height(32)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(16)
        .opacity(index === this.navTabs.length - 1 ? 0.3 : 1)
        .onClick(() => {
          this.moveTab(index, 1);
        })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private selectedShortcutRow(item: AppItem, index: number) {
    Row({ space: 10 }) {
      AppSymbolTile({ appId: item.id, tileSize: 34 })
      Column({ space: 1 }) {
        Text(item.name)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
        Text(item.category)
          .fontSize(10)
          .fontColor(AppColor.textTertiary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('↑')
        .fontSize(15)
        .fontColor(AppColor.textSecondary)
        .width(30)
        .height(30)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(15)
        .opacity(index === 0 ? 0.3 : 1)
        .onClick(() => {
          this.moveShortcut(index, -1);
        })
      Text('↓')
        .fontSize(15)
        .fontColor(AppColor.textSecondary)
        .width(30)
        .height(30)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(15)
        .opacity(index === this.shortcuts.length - 1 ? 0.3 : 1)
        .onClick(() => {
          this.moveShortcut(index, 1);
        })
      Text('移除')
        .fontSize(11)
        .fontColor(AppColor.error)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor(AppColor.surfaceVariant)
        .borderRadius(12)
        .onClick(() => {
          this.removeShortcut(item.id);
        })
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private availableShortcutRow(item: AppItem) {
    Row({ space: 10 }) {
      AppSymbolTile({ appId: item.id, tileSize: 32 })
      Column({ space: 1 }) {
        Text(item.name)
          .fontSize(14)
          .fontColor(AppColor.text)
        Text(item.desc)
          .fontSize(11)
          .fontColor(AppColor.textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button('添加')
        .fontSize(12)
        .fontColor(AppColor.seed)
        .backgroundColor(AppColor.brandLight)
        .height(30)
        .padding({ left: 12, right: 12 })
        .onClick(() => {
          this.addShortcut(item.id);
        })
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
    .alignItems(VerticalAlign.Center)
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
        Text('界面自定义')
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
          // 底部导航栏
          Column({ space: 10 }) {
            this.sectionHeader('底部导航栏', '勾选要显示的页签，用 ↑ ↓ 调整顺序；首页与「我的」固定显示。修改后立即生效。')
            Row() {
              ForEach(this.visibleNavTabs(), (tab: NavTabSetting) => {
                Column({ space: 4 }) {
                  SymbolGlyph(AppIcons.tabSymbolById(tab.id, false))
                    .fontSize(20)
                    .fontColor([AppColor.seed])
                    .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                  Text(this.metaFor(tab.id).label)
                    .fontSize(10)
                    .fontColor(AppColor.textSecondary)
                }
                .alignItems(HorizontalAlign.Center)
              }, (tab: NavTabSetting) => `preview-${tab.id}`)
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceEvenly)
            .padding({ top: 12, bottom: 12 })
            .backgroundColor(AppColor.surfaceVariant)
            .borderRadius(22)

            ForEach(this.navTabs, (item: NavTabSetting, index: number) => {
              this.navRow(item, index)
            }, (item: NavTabSetting) => `nav-${item.id}`)

            Row() {
              Text('恢复默认导航栏')
                .fontSize(13)
                .fontColor(AppColor.seed)
                .padding({ top: 6, bottom: 4 })
                .onClick(() => {
                  this.resetNavTabs();
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.End)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          // 首页常用功能
          Column({ space: 10 }) {
            this.sectionHeader('首页常用功能', `从全部应用里挑选显示在首页的快捷入口，最多 ${MAX_HOME_SHORTCUTS} 个，可用 ↑ ↓ 调整顺序。`)
            Row() {
              Text(`已选 ${this.shortcuts.length}/${MAX_HOME_SHORTCUTS}`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppColor.seed)
              Blank()
              Text('恢复默认')
                .fontSize(12)
                .fontColor(AppColor.seed)
                .onClick(() => {
                  this.resetShortcuts();
                })
            }
            .width('100%')
            .padding({ top: 2 })

            if (this.selectedApps().length > 0) {
              ForEach(this.selectedApps(), (item: AppItem, index: number) => {
                this.selectedShortcutRow(item, index)
              }, (item: AppItem) => `sel-${item.id}`)
            } else {
              Text('当前未选择任何常用功能，首页会隐藏「常用功能」模块。')
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .width('100%')
                .padding({ top: 4, bottom: 4 })
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          // 添加更多
          Column({ space: 8 }) {
            this.sectionHeader('添加常用功能', '点击「添加」加入首页；如果已达到上限，请先移除一个已选项。')
            ForEach(this.availableApps(), (item: AppItem) => {
              this.availableShortcutRow(item)
            }, (item: AppItem) => `avail-${item.id}`)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          Blank().height(28)
        }
        .width('100%')
        .padding({ left: AppSize.pagePadding, right: AppSize.pagePadding, top: 6 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}