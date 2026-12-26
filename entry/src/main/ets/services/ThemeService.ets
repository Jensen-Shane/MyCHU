import { common, Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { AppTheme, AppearanceMode } from '../common/Theme';
import { Prefs } from '../common/Prefs';

const KEY_APPEARANCE_MODE: string = 'appearance_mode';

/**
 * 应用外观模式（跟随系统 / 浅色 / 深色）的持久化与系统生效。
 * 切换后通过 appearanceRevision 通知根页面重建，保证所有 AppColor 动态取色刷新。
 */
export class ThemeService {
  static loadMode(): AppearanceMode {
    const saved = Prefs.getString(KEY_APPEARANCE_MODE, 'system');
    if (saved === 'light' || saved === 'dark' || saved === 'system') {
      return saved;
    }
    return 'system';
  }

  static modeLabel(mode: AppearanceMode): string {
    if (mode === 'dark') {
      return '深色';
    }
    if (mode === 'light') {
      return '浅色';
    }
    return '跟随系统';
  }

  static summaryText(): string {
    const mode = ThemeService.loadMode();
    if (mode === 'system') {
      return `跟随系统 · 当前${AppTheme.isDark ? '深色' : '浅色'}`;
    }
    return ThemeService.modeLabel(mode);
  }

  static colorModeOf(mode: AppearanceMode): ConfigurationConstant.ColorMode {
    if (mode === 'dark') {
      return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    if (mode === 'light') {
      return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  }

  private static isSystemDark(context: common.UIAbilityContext): boolean {
    try {
      return context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } catch (e) {
      return false;
    }
  }

  private static resolveDark(context: common.UIAbilityContext, mode: AppearanceMode): boolean {
    if (mode === 'dark') {
      return true;
    }
    if (mode === 'light') {
      return false;
    }
    return ThemeService.isSystemDark(context);
  }

  static applyColorMode(context: common.UIAbilityContext, mode: AppearanceMode): void {
    try {
      context.getApplicationContext().setColorMode(ThemeService.colorModeOf(mode));
    } catch (e) {
      // 某些生命周期阶段暂不可设置时忽略，状态栏会在页面重建后跟随主题
    }
  }

  static init(context: common.UIAbilityContext): void {
    const mode = ThemeService.loadMode();
    AppTheme.setState(mode, ThemeService.resolveDark(context, mode));
    ThemeService.applyColorMode(context, mode);
  }

  static setMode(context: common.UIAbilityContext, mode: AppearanceMode): void {
    Prefs.putString(KEY_APPEARANCE_MODE, mode);
    AppTheme.setState(mode, ThemeService.resolveDark(context, mode));
    ThemeService.applyColorMode(context, mode);
    const rev = AppStorage.get<number>('appearanceRevision') ?? 0;
    AppStorage.setOrCreate('appearanceRevision', rev + 1);
  }

  /** 系统深浅色变化：仅“跟随系统”模式下刷新应用主题。 */
  static onConfigurationUpdate(config: Configuration): void {
    if (ThemeService.loadMode() !== 'system') {
      return;
    }
    const dark = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    if (dark === AppTheme.isDark) {
      return;
    }
    AppTheme.setState('system', dark);
    const rev = AppStorage.get<number>('appearanceRevision') ?? 0;
    AppStorage.setOrCreate('appearanceRevision', rev + 1);
  }
}