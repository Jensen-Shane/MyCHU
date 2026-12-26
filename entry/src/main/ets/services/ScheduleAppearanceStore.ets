import { fileIo } from '@kit.CoreFileKit';
import { Prefs } from '../common/Prefs';
import { ScheduleAppearance } from '../model/ScheduleAppearance';

const KEY_APPEARANCE: string = 'schedule_appearance_v1';

export class ScheduleAppearanceStore {
  static load(): ScheduleAppearance {
    try {
      return ScheduleAppearance.fromJson(Prefs.getString(KEY_APPEARANCE, ''));
    } catch (e) {
      return new ScheduleAppearance();
    }
  }

  static save(appearance: ScheduleAppearance, previousImage: string): void {
    Prefs.putString(KEY_APPEARANCE, appearance.toJson());
    if (previousImage.length > 0 && previousImage !== appearance.backgroundImage) {
      ScheduleAppearanceStore.deleteImage(previousImage);
    }
    AppStorage.setOrCreate('scheduleAppearanceRevision', Date.now());
  }

  static reset(previousImage: string): ScheduleAppearance {
    const fresh = new ScheduleAppearance();
    ScheduleAppearanceStore.save(fresh, previousImage);
    return fresh;
  }

  static deleteImage(path: string): void {
    if (path.length === 0) {
      return;
    }
    try {
      fileIo.unlinkSync(path);
    } catch (e) {
      // 文件不存在或清理失败不影响外观保存
    }
  }

  /** 把相册选中的图片复制到应用沙箱，返回可直接给 Image 使用的本地路径。 */
  static importBackgroundImage(uri: string, filesDir: string): string {
    const destPath = `${filesDir}/schedule_bg_${Date.now()}.jpg`;
    const src = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    try {
      fileIo.copyFileSync(src.fd, destPath);
    } finally {
      fileIo.closeSync(src);
    }
    return destPath;
  }
}