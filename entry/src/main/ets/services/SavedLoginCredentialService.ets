import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs } from '../common/Prefs';

const TAG: string = 'MyCHU';
const ASSET_ALIAS: string = 'mychu_ids_credential';
const KEY_NOTICE_DECIDED: string = 'credential_capture_notice_decided';
const KEY_NOTICE_ACK: string = 'credential_capture_notice_ack';

export interface SavedLoginCredential {
  username: string;
  password: string;
}

/**
 * 校园统一身份账号密码的安全存储（HarmonyOS Asset Store Kit）。
 * 只在登录成功后保存，仅用于统一身份会话过期时静默重登；手动退出登录立即清除。
 * 不写入 Preferences，不打印密码或完整凭据。
 */
export class SavedLoginCredentialService {
  private static aliasBytes(): Uint8Array {
    return new util.TextEncoder().encodeInto(ASSET_ALIAS);
  }

  private static aliasQuery(): asset.AssetMap {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, SavedLoginCredentialService.aliasBytes());
    return query;
  }

  /** 登录页一次性说明是否已经做过选择（同意或暂不保存都算已决定）。 */
  static noticeDecided(): boolean {
    return Prefs.getBool(KEY_NOTICE_DECIDED, false);
  }

  static noticeAcknowledged(): boolean {
    return Prefs.getBool(KEY_NOTICE_ACK, false);
  }

  static ackNotice(): void {
    Prefs.putBool(KEY_NOTICE_DECIDED, true);
    Prefs.putBool(KEY_NOTICE_ACK, true);
  }

  static declineNotice(): void {
    Prefs.putBool(KEY_NOTICE_DECIDED, true);
    Prefs.putBool(KEY_NOTICE_ACK, false);
  }

  static async hasCredential(): Promise<boolean> {
    const credential = await SavedLoginCredentialService.read();
    return credential !== null;
  }

  /** 读取保存的账号密码；不存在或数据异常时返回 null。 */
  static async read(): Promise<SavedLoginCredential | null> {
    try {
      const query = SavedLoginCredentialService.aliasQuery();
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const results: Array<asset.AssetMap> = await asset.query(query);
      if (results.length === 0) {
        return null;
      }
      const secret = results[0].get(asset.Tag.SECRET);
      if (secret === undefined || !(secret instanceof Uint8Array)) {
        return null;
      }
      const text = util.TextDecoder.create('utf-8').decodeToString(secret as Uint8Array);
      const parsed = JSON.parse(text) as Record<string, Object>;
      const username = parsed['username'] === undefined || parsed['username'] === null ?
        '' : `${parsed['username'] as Object}`.trim();
      const password = parsed['password'] === undefined || parsed['password'] === null ?
        '' : `${parsed['password'] as Object}`;
      if (username.length === 0 || password.length === 0) {
        return null;
      }
      return { username: username, password: password };
    } catch (e) {
      const code = (e as BusinessError).code;
      if (code !== asset.ErrorCode.NOT_FOUND) {
        hilog.info(0x0000, TAG, 'saved credential read unavailable code=%{public}d', code);
      }
      return null;
    }
  }

  /** 保存（覆盖）账号密码到系统安全存储。成功返回 true。 */
  static async save(username: string, password: string): Promise<boolean> {
    const user = username.trim();
    if (user.length === 0 || password.length === 0) {
      return false;
    }
    try {
      const payload: SavedLoginCredential = { username: user, password: password };
      const secret = new util.TextEncoder().encodeInto(JSON.stringify(payload));
      const attrs: asset.AssetMap = new Map();
      attrs.set(asset.Tag.ALIAS, SavedLoginCredentialService.aliasBytes());
      attrs.set(asset.Tag.SECRET, secret);
      attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attrs.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE);
      let added = false;
      try {
        await asset.add(attrs);
        added = true;
      } catch (addError) {
        const addCode = (addError as BusinessError).code;
        if (addCode !== asset.ErrorCode.DUPLICATED) {
          hilog.error(0x0000, TAG, 'saved credential add failed code=%{public}d', addCode);
          return false;
        }
      }
      if (!added) {
        const update: asset.AssetMap = new Map();
        update.set(asset.Tag.SECRET, secret);
        await asset.update(SavedLoginCredentialService.aliasQuery(), update);
      }
      hilog.info(0x0000, TAG, 'saved credential stored securely');
      return true;
    } catch (e) {
      hilog.error(0x0000, TAG, 'saved credential save failed code=%{public}d',
        (e as BusinessError).code);
      return false;
    }
  }

  /** 清除保存的账号密码（手动退出登录、确认密码失效时调用）。 */
  static async clear(): Promise<void> {
    try {
      await asset.remove(SavedLoginCredentialService.aliasQuery());
    } catch (e) {
      const code = (e as BusinessError).code;
      if (code !== asset.ErrorCode.NOT_FOUND) {
        hilog.info(0x0000, TAG, 'saved credential clear code=%{public}d', code);
      }
    }
  }
}