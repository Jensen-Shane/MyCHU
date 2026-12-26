import { ScheduleEntry } from './Schedule';

/**
 * 课表用户图层（对齐原版 AcademicScheduleUserLayer）：
 * - overrides：按远程课程 key 保存用户修改后的副本；
 * - deletedKeys：用户删除的远程课程 key；
 * - added：用户手动添加的课程。
 * 原始教务课表单独保存在 schedule_current_v1，刷新教务后仍会重新叠加上这一图层。
 */
export class ScheduleUserLayer {
  overrides: Record<string, ScheduleEntry> = {};
  deletedKeys: string[] = [];
  added: ScheduleEntry[] = [];

  hasChanges(): boolean {
    return Object.keys(this.overrides).length > 0 || this.deletedKeys.length > 0 || this.added.length > 0;
  }

  isDeleted(key: string): boolean {
    return this.deletedKeys.indexOf(key) >= 0;
  }

  toJson(): Record<string, Object> {
    const obj: Record<string, Object> = {};
    const overridesObj: Record<string, Object> = {};
    for (const key of Object.keys(this.overrides)) {
      overridesObj[key] = this.overrides[key].toJson();
    }
    obj['overrides'] = overridesObj;
    obj['deletedKeys'] = this.deletedKeys;
    const addedList: Record<string, Object>[] = [];
    for (const entry of this.added) {
      addedList.push(entry.toJson());
    }
    obj['added'] = addedList;
    return obj;
  }

  static fromJson(raw: Record<string, Object>): ScheduleUserLayer {
    const layer = new ScheduleUserLayer();
    const overridesRaw = raw['overrides'];
    if (overridesRaw !== null && overridesRaw !== undefined && typeof overridesRaw === 'object' &&
      !Array.isArray(overridesRaw)) {
      const map = overridesRaw as Record<string, Object>;
      for (const key of Object.keys(map)) {
        const value = map[key];
        if (value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value)) {
          layer.overrides[key] = ScheduleEntry.fromJson(value as Record<string, Object>);
        }
      }
    }
    const deletedRaw = raw['deletedKeys'];
    if (Array.isArray(deletedRaw)) {
      for (const item of deletedRaw as Object[]) {
        if (typeof item === 'string') {
          layer.deletedKeys.push(item as string);
        }
      }
    }
    const addedRaw = raw['added'];
    if (Array.isArray(addedRaw)) {
      for (const item of addedRaw as Object[]) {
        if (item !== null && item !== undefined && typeof item === 'object' && !Array.isArray(item)) {
          layer.added.push(ScheduleEntry.fromJson(item as Record<string, Object>));
        }
      }
    }
    return layer;
  }
}