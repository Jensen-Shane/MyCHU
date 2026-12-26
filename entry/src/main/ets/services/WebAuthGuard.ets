import { router } from '@kit.ArkUI';
import { AuthService, SessionEnsureOutcome, SessionEnsureResult } from './AuthService';

/**
 * 页面级自动续期守卫：
 * WebView 落到学校登录页时强制恢复一次（静默重登 + 重新同步 Cookie），
 * 恢复成功后只重载当前页面一次；再次落到登录页或无法静默恢复时提示重新验证，
 * 避免页面在重定向之间死循环。
 */
export class WebAuthGuard {
  private running: boolean = false;
  private used: boolean = false;
  private promptShown: boolean = false;

  reset(): void {
    this.running = false;
    this.used = false;
    this.promptShown = false;
  }

  isRunning(): boolean {
    return this.running;
  }

  /** 页面已加载到正常业务页：结束本轮恢复状态，允许下一次会话过期时再次自动续期。 */
  markHealthy(): void {
    if (!this.running) {
      this.used = false;
      this.promptShown = false;
    }
  }

  async recover(onRecovered: () => void): Promise<SessionEnsureResult> {
    if (this.running) {
      return {
        ok: false,
        outcome: SessionEnsureOutcome.RETRYABLE,
        message: '正在自动恢复登录，请稍候…',
        retryable: true,
        needManualLogin: false
      };
    }
    if (this.used) {
      return {
        ok: false,
        outcome: SessionEnsureOutcome.REAUTH_REQUIRED,
        message: '登录状态仍未恢复，请重新验证登录。',
        retryable: false,
        needManualLogin: true
      };
    }
    this.used = true;
    this.running = true;
    let result: SessionEnsureResult;
    try {
      result = await AuthService.recoverAfterRedirect();
    } catch (e) {
      result = {
        ok: false,
        outcome: SessionEnsureOutcome.RETRYABLE,
        message: '恢复登录时出现异常，请稍后重试。',
        retryable: true,
        needManualLogin: false
      };
    }
    this.running = false;
    if (result.ok) {
      try {
        onRecovered();
      } catch (e) {
        // 重载页面失败时交给页面的错误处理/用户重试
      }
      return result;
    }
    return result;
  }

  /** 需要人工重新验证时弹一次对话框，提供直接去登录页的入口。 */
  promptIfNeeded(result: SessionEnsureResult): void {
    if (!result.needManualLogin || this.promptShown) {
      return;
    }
    this.promptShown = true;
    AlertDialog.show({
      title: '需要重新验证登录',
      message: result.message,
      primaryButton: {
        value: '稍后',
        action: () => {
        }
      },
      secondaryButton: {
        value: '去登录',
        action: () => {
          router.pushUrl({ url: 'pages/LoginPage' });
        }
      }
    });
  }
}