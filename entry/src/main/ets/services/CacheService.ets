import { Prefs } from '../common/Prefs';
import { CalendarStore } from './CalendarStore';
import { NoticeStore } from './NoticeStore';

/**
 * 清理本机临时缓存：只清可重新拉取的内容缓存，
 * 保留登录态、课表、课表外观/设置、空教室授权 token 与已选周次。
 */
export class CacheService {
  static clearTemporaryCaches(): void {
    Prefs.remove('grades_report_v1');
    Prefs.remove('grades_fetched_at_v1');
    NoticeStore.clear();
    CalendarStore.clear();
    Prefs.remove('roomis_locations_v1');
    Prefs.remove('roomis_locations_at_v1');
    AppStorage.setOrCreate('noticeRevision', Date.now());
  }
}