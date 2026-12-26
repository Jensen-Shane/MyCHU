import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs } from '../common/Prefs';
import { WidgetUpdater } from '../services/WidgetUpdater';

const TAG: string = 'MyCHUWidget';
const DEFAULT_FORM_NAME: string = 'today_schedule';

function paramText(params: Record<string, Object> | undefined, key: string): string {
  if (params === undefined) {
    return '';
  }
  const value = params[key];
  if (value === undefined || value === null) {
    return '';
  }
  return `${value}`;
}

/**
 * 桌面卡片提供方：只负责初始数据、系统定时刷新与移除记录，业务数据由 WidgetDataBuilder 从本地课表生成。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want) {
    Prefs.reload(this.context);
    const params = want.parameters;
    const formId = paramText(params, 'ohos.extra.param.key.form_identity');
    let formName = paramText(params, 'ohos.extra.param.key.form_name');
    if (formName.length === 0) {
      formName = DEFAULT_FORM_NAME;
    }
    if (formId.length > 0) {
      WidgetUpdater.addForm(this.context, formId, formName);
    }
    hilog.info(0x0000, TAG, 'onAddForm id=%{public}s name=%{public}s', formId, formName);
    return formBindingData.createFormBindingData(WidgetUpdater.payloadFor(formName));
  }

  onUpdateForm(formId: string) {
    Prefs.reload(this.context);
    const record = WidgetUpdater.findRecord(this.context, formId);
    if (record === null) {
      hilog.warn(0x0000, TAG, 'onUpdateForm unknown formId=%{public}s', formId);
      return;
    }
    WidgetUpdater.updateOne(record.formId, record.formName).then(() => {
      hilog.info(0x0000, TAG, 'onUpdateForm refreshed id=%{public}s name=%{public}s', record.formId, record.formName);
    }).catch((err: BusinessError) => {
      hilog.error(0x0000, TAG, 'onUpdateForm failed id=%{public}s code=%{public}d msg=%{public}s',
        record.formId, err.code, err.message);
    });
  }

  onRemoveForm(formId: string) {
    WidgetUpdater.removeForm(this.context, formId);
    hilog.info(0x0000, TAG, 'onRemoveForm id=%{public}s', formId);
  }

  onAcquireFormState(want: Want) {
    return formInfo.FormState.READY;
  }
}