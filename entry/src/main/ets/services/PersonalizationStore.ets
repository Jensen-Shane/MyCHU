import { Prefs } from '../common/Prefs';
import { Catalog } from '../model/Catalog';
import {
  DEFAULT_HOME_SHORTCUTS,
  MAX_HOME_SHORTCUTS,
  NAV_TAB_INFOS,
  NavTabInfo,
  NavTabSetting
} from '../model/Personalization';

const KEY_NAV_TABS: string = 'nav_tabs_config';
const KEY_HOME_SHORTCUTS: string = 'home_shortcuts_config';

/**
 * 界面个性化配置：底部导航栏（内容/顺序）与首页常用功能（选择/顺序）。
 * 保存后递增 AppStorage 中的 revision，供 Index / HomeView 即时刷新。
 */
export class PersonalizationStore {
  private static bump(key: string): void {
    const rev = AppStorage.get<number>(key) ?? 0;
    AppStorage.setOrCreate(key, rev + 1);
  }

  static defaultNavTabs(): NavTabSetting[] {
    const out: NavTabSetting[] = [];
    for (const info of NAV_TAB_INFOS) {
      out.push(new NavTabSetting(info.id, true));
    }
    return out;
  }

  private static normalizeNavTabs(input: NavTabSetting[]): NavTabSetting[] {
    const out: NavTabSetting[] = [];
    const used: Set<string> = new Set<string>();
    for (const item of input) {
      if (used.has(item.id)) {
        continue;
      }
      const info = PersonalizationStore.findInfo(item.id);
      if (info === null) {
        continue;
      }
      out.push(new NavTabSetting(info.id, info.fixed ? true : item.visible));
      used.add(info.id);
    }
    for (const info of NAV_TAB_INFOS) {
      if (!used.has(info.id)) {
        out.push(new NavTabSetting(info.id, true));
      }
    }
    return out;
  }

  static findInfo(id: string): NavTabInfo | null {
    for (const info of NAV_TAB_INFOS) {
      if (info.id === id) {
        return info;
      }
    }
    return null;
  }

  static labelFor(id: string): string {
    const info = PersonalizationStore.findInfo(id);
    return info !== null ? info.label : id;
  }

  static loadNavTabs(): NavTabSetting[] {
    const text = Prefs.getString(KEY_NAV_TABS, '');
    if (text.length === 0) {
      return PersonalizationStore.defaultNavTabs();
    }
    try {
      const raw = JSON.parse(text) as Object[];
      if (!Array.isArray(raw) || raw.length === 0) {
        return PersonalizationStore.defaultNavTabs();
      }
      const parsed: NavTabSetting[] = [];
      for (const obj of raw) {
        const rec = obj as Record<string, Object>;
        const idValue = rec['id'];
        if (idValue === undefined || idValue === null) {
          continue;
        }
        const id = idValue.toString();
        const visValue = rec['visible'];
        const visible = visValue === undefined || visValue === null ? true : visValue.toString() === 'true';
        parsed.push(new NavTabSetting(id, visible));
      }
      return PersonalizationStore.normalizeNavTabs(parsed);
    } catch (e) {
      return PersonalizationStore.defaultNavTabs();
    }
  }

  static saveNavTabs(tabs: NavTabSetting[]): void {
    const normalized = PersonalizationStore.normalizeNavTabs(tabs);
    Prefs.putString(KEY_NAV_TABS, JSON.stringify(normalized));
    PersonalizationStore.bump('navTabsRevision');
  }

  static resetNavTabs(): NavTabSetting[] {
    const defaults = PersonalizationStore.defaultNavTabs();
    PersonalizationStore.saveNavTabs(defaults);
    return defaults;
  }

  static visibleTabIds(): string[] {
    const out: string[] = [];
    for (const tab of PersonalizationStore.loadNavTabs()) {
      if (tab.visible) {
        out.push(tab.id);
      }
    }
    return out;
  }

  static visibleTabIndex(id: string): number {
    const ids = PersonalizationStore.visibleTabIds();
    for (let i = 0; i < ids.length; i++) {
      if (ids[i] === id) {
        return i;
      }
    }
    return -1;
  }

  static defaultShortcuts(): string[] {
    const out: string[] = [];
    for (const id of DEFAULT_HOME_SHORTCUTS) {
      out.push(id);
    }
    return out;
  }

  private static validAppIds(): Set<string> {
    const ids: Set<string> = new Set<string>();
    for (const item of Catalog.all()) {
      if (item.ready) {
        ids.add(item.id);
      }
    }
    return ids;
  }

  private static normalizeShortcuts(ids: string[]): string[] {
    const valid = PersonalizationStore.validAppIds();
    const out: string[] = [];
    const used: Set<string> = new Set<string>();
    for (const id of ids) {
      if (!valid.has(id) || used.has(id)) {
        continue;
      }
      out.push(id);
      used.add(id);
      if (out.length >= MAX_HOME_SHORTCUTS) {
        break;
      }
    }
    return out;
  }

  static loadShortcuts(): string[] {
    const text = Prefs.getString(KEY_HOME_SHORTCUTS, '');
    if (text.length === 0) {
      return PersonalizationStore.defaultShortcuts();
    }
    try {
      const raw = JSON.parse(text) as Object[];
      if (!Array.isArray(raw)) {
        return PersonalizationStore.defaultShortcuts();
      }
      const ids: string[] = [];
      for (const obj of raw) {
        if (obj !== undefined && obj !== null) {
          ids.push(obj.toString());
        }
      }
      return PersonalizationStore.normalizeShortcuts(ids);
    } catch (e) {
      return PersonalizationStore.defaultShortcuts();
    }
  }

  static saveShortcuts(ids: string[]): string[] {
    const normalized = PersonalizationStore.normalizeShortcuts(ids);
    Prefs.putString(KEY_HOME_SHORTCUTS, JSON.stringify(normalized));
    PersonalizationStore.bump('homeShortcutsRevision');
    return normalized;
  }

  static resetShortcuts(): string[] {
    return PersonalizationStore.saveShortcuts(PersonalizationStore.defaultShortcuts());
  }
}