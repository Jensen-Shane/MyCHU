/**
 * MyCHU 主题色（对齐原版 AppBrand / AppPalette 的品牌色锚点）。
 * 支持浅色 / 深色两套配色：页面通过 AppColor 动态 getter 取色，切换主题后重建根页面即可全局生效。
 * 品牌深蓝 #0A5CAD，品牌浅蓝 #E5EEFF，暖白背景 #F7F6FA，深色背景 #0F1217。
 */
export type AppearanceMode = 'system' | 'light' | 'dark';

export class AppTheme {
  static mode: AppearanceMode = 'light';
  static isDark: boolean = false;

  static setState(mode: AppearanceMode, isDark: boolean): void {
    AppTheme.mode = mode;
    AppTheme.isDark = isDark;
  }
}

export class AppColor {
  static get seed(): string {
    return AppTheme.isDark ? '#3F87E8' : '#0A5CAD';
  }

  static get seedDark(): string {
    return AppTheme.isDark ? '#8ABFFF' : '#004689';
  }

  static get brandLight(): string {
    return AppTheme.isDark ? '#1E2F49' : '#E5EEFF';
  }

  static get brandLightStrong(): string {
    return AppTheme.isDark ? '#273D5E' : '#D5E3FF';
  }

  static get navy(): string {
    return AppTheme.isDark ? '#DCE8FF' : '#001E3B';
  }

  static get bg(): string {
    return AppTheme.isDark ? '#0F1217' : '#F7F6FA';
  }

  static get card(): string {
    return AppTheme.isDark ? '#191D24' : '#FFFFFF';
  }

  static get text(): string {
    return AppTheme.isDark ? '#F1F4F8' : '#1A1C1E';
  }

  static get textSecondary(): string {
    return AppTheme.isDark ? '#A8B0BB' : '#5F6368';
  }

  static get textTertiary(): string {
    return AppTheme.isDark ? '#7D8693' : '#8A9099';
  }

  static get divider(): string {
    return AppTheme.isDark ? '#2B313B' : '#E8EAED';
  }

  static get success(): string {
    return AppTheme.isDark ? '#63CE84' : '#2E7D32';
  }

  static get warning(): string {
    return AppTheme.isDark ? '#F0B05A' : '#B26A00';
  }

  static get error(): string {
    return AppTheme.isDark ? '#FF8B80' : '#BA1A1A';
  }

  static get surfaceVariant(): string {
    return AppTheme.isDark ? '#232832' : '#EEF1F7';
  }

  static get tileBg(): string {
    return AppTheme.isDark ? '#1F314A' : '#E6EFFF';
  }

  static get glass(): string {
    return AppTheme.isDark ? 'rgba(25,29,36,0.94)' : 'rgba(255,255,255,0.94)';
  }

  static get glassStrong(): string {
    return AppTheme.isDark ? 'rgba(25,29,36,0.97)' : 'rgba(255,255,255,0.97)';
  }

  static get glassSoft(): string {
    return AppTheme.isDark ? 'rgba(25,29,36,0.82)' : 'rgba(255,255,255,0.82)';
  }
}

export class AppSize {
  static readonly pagePadding: number = 16;
  static readonly cardRadius: number = 20;
  static readonly cardRadiusSmall: number = 14;
  static readonly gap: number = 12;
}