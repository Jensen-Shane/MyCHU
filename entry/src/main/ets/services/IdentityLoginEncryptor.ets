import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

const AES_CHARS: string = 'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';

export interface LoginEncryptVector {
  password: string;
  salt: string;
  prefix: string;
  iv: string;
  expectedBase64: string;
}

/**
 * 复刻学校统一身份认证登录页 encrypt.js 的密码加密逻辑（对齐原项目 identity_login_encryptor.dart）：
 * 1. 明文 = randomString(64) + password；
 * 2. AES-128-CBC + PKCS7，key 为登录页 pwdEncryptSalt 的 UTF-8 字节，IV 为 randomString(16) 的 UTF-8 字节；
 * 3. 输出为原始密文的 Base64（不带 Salted__ 前缀）。
 *
 * 这里的随机前缀只用于登录提交加密；本地密码本身由 Asset Store Kit 安全存储保护。
 */
export class IdentityLoginEncryptor {
  static randomString(length: number): string {
    const random = cryptoFramework.createRandom();
    const seed = random.generateRandomSync(length);
    let out = '';
    for (let i = 0; i < length; i++) {
      out += AES_CHARS.charAt(seed.data[i] % AES_CHARS.length);
    }
    return out;
  }

  /** 生产用：每次提交生成新的 64 位前缀与 16 位 IV。 */
  static async encryptPassword(password: string, salt: string): Promise<string> {
    const prefix = IdentityLoginEncryptor.randomString(64);
    const ivText = IdentityLoginEncryptor.randomString(16);
    return IdentityLoginEncryptor.encryptWithFixedRandom(password, salt, prefix, ivText);
  }

  /** 固定随机串版本，供测试向量比对与排查使用。 */
  static async encryptWithFixedRandom(password: string, salt: string, prefix: string, ivText: string): Promise<string> {
    const encoder = new util.TextEncoder();
    const plainBytes = encoder.encodeInto(prefix + password);
    const keyBytes = encoder.encodeInto(salt);
    const ivBytes = encoder.encodeInto(ivText);

    const symKeyGenerator = cryptoFramework.createSymKeyGenerator('AES128');
    const symKey = await symKeyGenerator.convertKey({ data: keyBytes });
    const cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
    const ivParams: cryptoFramework.IvParamsSpec = {
      algName: 'IvParamsSpec',
      iv: { data: ivBytes }
    };
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, ivParams);
    const encrypted = await cipher.doFinal({ data: plainBytes });
    return new util.Base64Helper().encodeToStringSync(encrypted.data);
  }

  /**
   * 与 Node/crypto（AES-128-CBC/PKCS7）独立计算结果一致的固定向量。
   * 用于在模拟器上快速确认 ArkTS 加密实现没有偏差，不参与真实登录。
   */
  static testVector(): LoginEncryptVector {
    return {
      password: 'TestPass#2026',
      salt: 'REWFlQgUggbitNfs',
      prefix: 'ABCDEFGHJKABCDEFGHJKABCDEFGHJKABCDEFGHJKABCDEFGHJKABCDEFGHJKMNPQ',
      iv: 'ABCDEFGHJKLMNPQR',
      expectedBase64: 'ofEjHjZHWV3fXY29SRGSPPsvYcoedFYcV7sBa6TZvzsrVz64bdrFV4Y5nAXuTWz+3uuyD5E0uyIZRVHlam5sSJxtYQ1jsSleMuKpxpVmRp0='
    };
  }
}