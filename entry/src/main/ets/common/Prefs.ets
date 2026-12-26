import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

/**
 * 轻量本地存储封装（HarmonyOS Preferences，落盘在应用沙箱内）。
 * 账号密码等敏感信息后续接入 Asset Store Kit / 加密存储。
 */
export class Prefs {
  private static store: preferences.Preferences | null = null;

  static init(context: common.Context): void {
    if (Prefs.store !== null) {
      return;
    }
    Prefs.store = preferences.getPreferencesSync(context, { name: 'mychu_prefs' });
  }

  /** 卡片等独立进程重新从磁盘加载偏好，避免读到本进程上一次缓存的旧课表。 */
  static reload(context: common.Context): void {
    try {
      preferences.removePreferencesFromCacheSync(context, { name: 'mychu_prefs' });
    } catch (e) {
      // 首次打开时尚无缓存，忽略即可
    }
    Prefs.store = preferences.getPreferencesSync(context, { name: 'mychu_prefs' });
  }

  static getString(key: string, defValue: string = ''): string {
    const s = Prefs.store;
    if (s === null) {
      return defValue;
    }
    const value = s.getSync(key, defValue);
    return typeof value === 'string' ? value : defValue;
  }

  static putString(key: string, value: string): void {
    const s = Prefs.store;
    if (s === null) {
      return;
    }
    s.putSync(key, value);
    s.flush();
  }

  static getBool(key: string, defValue: boolean = false): boolean {
    const s = Prefs.store;
    if (s === null) {
      return defValue;
    }
    const value = s.getSync(key, defValue);
    return typeof value === 'boolean' ? value : defValue;
  }

  static putBool(key: string, value: boolean): void {
    const s = Prefs.store;
    if (s === null) {
      return;
    }
    s.putSync(key, value);
    s.flush();
  }

  static remove(key: string): void {
    const s = Prefs.store;
    if (s === null) {
      return;
    }
    s.deleteSync(key);
    s.flush();
  }
}