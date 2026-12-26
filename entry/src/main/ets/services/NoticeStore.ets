import { Prefs } from '../common/Prefs';
import { NoticeColumn, PortalNotice } from '../model/Notice';

const KEY_PAGE1: string = 'notices_page1_v1';
const KEY_PAGE1_AT: string = 'notices_page1_at_v1';
const KEY_COLUMNS: string = 'notices_columns_v1';

/**
 * 通知公告本地缓存：首页列表与栏目摘要落盘，离线/弱网时保留最近一次内容。
 * 对齐原版 mobile.notices.v1 持久摘要缓存（30 分钟内可复用）。
 */
export class NoticeStore {
  static loadFirstPage(): PortalNotice[] {
    const raw = Prefs.getString(KEY_PAGE1, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as Object;
      if (!Array.isArray(arr)) {
        return [];
      }
      const out: PortalNotice[] = [];
      for (const item of arr as Object[]) {
        if (item === null || item === undefined || typeof item !== 'object' || Array.isArray(item)) {
          continue;
        }
        const notice = PortalNotice.fromJson(item as Record<string, Object>);
        if (notice.id.length > 0 && notice.title.length > 0) {
          out.push(notice);
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  static saveFirstPage(notices: PortalNotice[]): void {
    const arr: Record<string, Object>[] = [];
    for (const n of notices) {
      arr.push(n.toJson());
    }
    Prefs.putString(KEY_PAGE1, JSON.stringify(arr));
    Prefs.putString(KEY_PAGE1_AT, `${Date.now()}`);
  }

  static fetchedAt(): number {
    const raw = Prefs.getString(KEY_PAGE1_AT, '');
    const n = parseInt(raw, 10);
    return isNaN(n) ? 0 : n;
  }

  static loadColumns(): NoticeColumn[] {
    const raw = Prefs.getString(KEY_COLUMNS, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as Object;
      if (!Array.isArray(arr)) {
        return [];
      }
      const out: NoticeColumn[] = [];
      for (const item of arr as Object[]) {
        if (item === null || item === undefined || typeof item !== 'object' || Array.isArray(item)) {
          continue;
        }
        const c = NoticeColumn.fromJson(item as Record<string, Object>);
        if (c.tagId.length > 0 && c.tagName.length > 0) {
          out.push(c);
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  static saveColumns(columns: NoticeColumn[]): void {
    const arr: Record<string, Object>[] = [];
    for (const c of columns) {
      arr.push(c.toJson());
    }
    Prefs.putString(KEY_COLUMNS, JSON.stringify(arr));
  }

  /** 阅读详情后同步已读状态到首页缓存（供返回列表与首页预览使用）。 */
  static updateRead(messageId: string, read: boolean): void {
    const list = NoticeStore.loadFirstPage();
    let changed = false;
    for (const n of list) {
      if (n.id === messageId && n.read !== read) {
        n.read = read;
        changed = true;
      }
    }
    if (changed) {
      const arr: Record<string, Object>[] = [];
      for (const n of list) {
        arr.push(n.toJson());
      }
      Prefs.putString(KEY_PAGE1, JSON.stringify(arr));
    }
  }

  static clear(): void {
    Prefs.remove(KEY_PAGE1);
    Prefs.remove(KEY_PAGE1_AT);
    Prefs.remove(KEY_COLUMNS);
  }
}