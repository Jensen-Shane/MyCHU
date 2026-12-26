import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formProvider } from '@kit.FormKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs } from '../common/Prefs';
import { WidgetDataBuilder } from './WidgetDataBuilder';

const RECORD_STORE_NAME: string = 'mychu_widget_records';
const KEY_FORM_RECORDS: string = 'widget_form_ids_v1';
const TAG: string = 'MyCHUWidget';

export class WidgetFormRecord {
  formId: string;
  formName: string;

  constructor(formId: string, formName: string) {
    this.formId = formId;
    this.formName = formName;
  }
}

/**
 * 桌面卡片刷新管理：
 * - FormExtensionAbility 在 onAddForm/onRemoveForm 时维护已添加卡片的 formId；
 * - 主应用在课表变更、回到前台时按记录逐个调用 formProvider.updateForm 推送新数据；
 * - 卡片记录单独存放在 mychu_widget_records，每次操作前清理缓存重新读盘，避免主应用与卡片进程缓存不同步。
 */
export class WidgetUpdater {
  static loadRecords(context: common.Context): WidgetFormRecord[] {
    const out: WidgetFormRecord[] = [];
    try {
      preferences.removePreferencesFromCacheSync(context, { name: RECORD_STORE_NAME });
      const store = preferences.getPreferencesSync(context, { name: RECORD_STORE_NAME });
      const value = store.getSync(KEY_FORM_RECORDS, '');
      if (typeof value !== 'string' || value.length === 0) {
        return out;
      }
      const parsed = JSON.parse(value as string) as Object;
      if (!Array.isArray(parsed)) {
        return out;
      }
      for (const item of parsed as Object[]) {
        if (item === null || typeof item !== 'object' || Array.isArray(item)) {
          continue;
        }
        const map = item as Record<string, Object>;
        const idVal = map['formId'];
        const nameVal = map['formName'];
        if (idVal === undefined || idVal === null) {
          continue;
        }
        const idText = `${idVal}`;
        const nameText = nameVal === undefined || nameVal === null ? 'today_schedule' : `${nameVal}`;
        if (idText.length > 0) {
          out.push(new WidgetFormRecord(idText, nameText));
        }
      }
    } catch (e) {
      hilog.error(0x0000, TAG, 'load widget records failed: %{public}s', JSON.stringify(e));
    }
    return out;
  }

  private static saveRecords(context: common.Context, records: WidgetFormRecord[]): void {
    try {
      preferences.removePreferencesFromCacheSync(context, { name: RECORD_STORE_NAME });
      const store = preferences.getPreferencesSync(context, { name: RECORD_STORE_NAME });
      const rawList: Record<string, string>[] = [];
      for (const r of records) {
        const row: Record<string, string> = {};
        row['formId'] = r.formId;
        row['formName'] = r.formName;
        rawList.push(row);
      }
      store.putSync(KEY_FORM_RECORDS, JSON.stringify(rawList));
      store.flushSync();
    } catch (e) {
      hilog.error(0x0000, TAG, 'save widget records failed: %{public}s', JSON.stringify(e));
    }
  }

  static findRecord(context: common.Context, formId: string): WidgetFormRecord | null {
    for (const r of WidgetUpdater.loadRecords(context)) {
      if (r.formId === formId) {
        return r;
      }
    }
    return null;
  }

  static addForm(context: common.Context, formId: string, formName: string): void {
    const records = WidgetUpdater.loadRecords(context);
    for (const r of records) {
      if (r.formId === formId) {
        r.formName = formName;
        WidgetUpdater.saveRecords(context, records);
        return;
      }
    }
    records.push(new WidgetFormRecord(formId, formName));
    WidgetUpdater.saveRecords(context, records);
    hilog.info(0x0000, TAG, 'widget added formId=%{public}s name=%{public}s total=%{public}d',
      formId, formName, records.length);
  }

  static removeForm(context: common.Context, formId: string): void {
    const records = WidgetUpdater.loadRecords(context);
    const kept: WidgetFormRecord[] = [];
    for (const r of records) {
      if (r.formId !== formId) {
        kept.push(r);
      }
    }
    WidgetUpdater.saveRecords(context, kept);
    hilog.info(0x0000, TAG, 'widget removed formId=%{public}s total=%{public}d', formId, kept.length);
  }

  static payloadFor(formName: string): Record<string, string> {
    if (formName === 'weekly_schedule') {
      return WidgetDataBuilder.weekly();
    }
    return WidgetDataBuilder.today();
  }

  static updateOne(formId: string, formName: string): Promise<void> {
    const data = WidgetUpdater.payloadFor(formName);
    return formProvider.updateForm(formId, formBindingData.createFormBindingData(data));
  }

  /** 刷新桌面上所有 MyCHU 卡片；调用前若当前进程尚未初始化 Prefs，会自动初始化。 */
  static refreshAll(context: common.Context): void {
    Prefs.init(context);
    const records = WidgetUpdater.loadRecords(context);
    if (records.length === 0) {
      return;
    }
    for (const r of records) {
      WidgetUpdater.updateOne(r.formId, r.formName).then(() => {
        hilog.info(0x0000, TAG, 'widget refreshed formId=%{public}s name=%{public}s', r.formId, r.formName);
      }).catch((err: BusinessError) => {
        hilog.error(0x0000, TAG, 'widget refresh failed formId=%{public}s code=%{public}d msg=%{public}s',
          r.formId, err.code, err.message);
      });
    }
  }
}