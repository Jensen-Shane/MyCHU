/**
 * 课表外观模型，对齐原版 AcademicScheduleAppearance / AcademicScheduleStyle。
 * 自用版只支持浅色主题，因此仅保留浅色配色、背景与显示参数。
 */
export class ScheduleStyle {
  showGrid: boolean = false;
  showPeriodTime: boolean = true;
  showSaturday: boolean = true;
  showSunday: boolean = true;
  showNonCurrent: boolean = false;
  borderUsesCourseColor: boolean = true;
  cellHeight: number = 68;
  cornerRadius: number = 8;
  courseFontSize: number = 12;
  headerFontSize: number = 11;

  toJson(): Record<string, Object> {
    const obj: Record<string, Object> = {};
    obj['showGrid'] = this.showGrid;
    obj['showPeriodTime'] = this.showPeriodTime;
    obj['showSaturday'] = this.showSaturday;
    obj['showSunday'] = this.showSunday;
    obj['showNonCurrent'] = this.showNonCurrent;
    obj['borderUsesCourseColor'] = this.borderUsesCourseColor;
    obj['cellHeight'] = this.cellHeight;
    obj['cornerRadius'] = this.cornerRadius;
    obj['courseFontSize'] = this.courseFontSize;
    obj['headerFontSize'] = this.headerFontSize;
    return obj;
  }

  static fromJson(raw: Object | null | undefined): ScheduleStyle {
    const style = new ScheduleStyle();
    if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
      return style;
    }
    const map = raw as Record<string, Object>;
    style.showGrid = ScheduleAppearance.boolValue(map['showGrid'], false);
    style.showPeriodTime = ScheduleAppearance.boolValue(map['showPeriodTime'], true);
    style.showSaturday = ScheduleAppearance.boolValue(map['showSaturday'], true);
    style.showSunday = ScheduleAppearance.boolValue(map['showSunday'], true);
    style.showNonCurrent = ScheduleAppearance.boolValue(map['showNonCurrent'], false);
    style.borderUsesCourseColor = ScheduleAppearance.boolValue(map['borderUsesCourseColor'], true);
    style.cellHeight = ScheduleAppearance.numberValue(map['cellHeight'], 68, 40, 100);
    style.cornerRadius = ScheduleAppearance.numberValue(map['cornerRadius'], 8, 0, 20);
    style.courseFontSize = ScheduleAppearance.numberValue(map['courseFontSize'], 12, 9, 18);
    style.headerFontSize = ScheduleAppearance.numberValue(map['headerFontSize'], 11, 9, 18);
    return style;
  }
}

export class ScheduleCellColor {
  bg: string = '';
  fg: string = '';
  border: string = '';

  constructor(bg: string, fg: string, border: string) {
    this.bg = bg;
    this.fg = fg;
    this.border = border;
  }
}

/** 15 个课程槽位，切换配色预设不会重新分配课程颜色。 */
const CLASSIC_BG: string[] = [
  '#E3F2FD', '#E0F2F1', '#FFF3E0', '#F3E5F5', '#F1F8E9',
  '#E8EAF6', '#FCE4EC', '#E0F7FA', '#FFE8E2', '#FAF2D3',
  '#E1EFFA', '#F5E5FA', '#E0F0EE', '#F3E9DE', '#EDE7F6'
];
const CLASSIC_FG: string[] = [
  '#1555A0', '#00695C', '#995000', '#7B1FA2', '#456B23',
  '#283593', '#AD1457', '#006775', '#873F30', '#6B5717',
  '#285B7C', '#743583', '#285E55', '#70502C', '#65448A'
];
const OCEAN_BG: string[] = [
  '#D4ECFA', '#CFEEE9', '#DCEBDD', '#DCE3FA', '#CCEAF0',
  '#DAEFEA', '#D9E9F7', '#D9E3EF', '#CCE4DF', '#E1EDDF',
  '#CFE3F3', '#D1E9ED', '#DFE8F5', '#CCE8E3', '#E2EFE9'
];
const OCEAN_FG: string[] = [
  '#174C6B', '#17584C', '#385A39', '#374D80', '#195B69',
  '#345D49', '#2E5272', '#3E526E', '#2B5C4C', '#455D39',
  '#285473', '#2B5A61', '#3F5475', '#2A6054', '#435F4B'
];
const SUNSET_BG: string[] = [
  '#F8D9C6', '#F3D0D6', '#F6E1BB', '#ECD3DE', '#F7CEBE',
  '#E9D3CC', '#F4D9CD', '#F5DCBD', '#EDCCD4', '#EDDCC9',
  '#F6D6BE', '#EBD4E4', '#F1CFC5', '#F3E0C6', '#E8CED6'
];
const SUNSET_FG: string[] = [
  '#81451F', '#853F53', '#74531A', '#74465E', '#88432B',
  '#70503D', '#805035', '#7D541C', '#804259', '#71523A',
  '#864A25', '#704464', '#864A3B', '#72532B', '#764559'
];

export class SchedulePaletteOption {
  id: string = '';
  label: string = '';
  colors: string[] = [];

  constructor(id: string, label: string, colors: string[]) {
    this.id = id;
    this.label = label;
    this.colors = colors;
  }
}

export const SCHEDULE_PALETTES: SchedulePaletteOption[] = [
  new SchedulePaletteOption('classic', '经典浅彩', CLASSIC_BG),
  new SchedulePaletteOption('ocean', '海盐蓝绿', OCEAN_BG),
  new SchedulePaletteOption('sunset', '落日橘粉', SUNSET_BG)
];

/** 自定义课程颜色可选色板（与预设同风格的低饱和浅色）。 */
export const SCHEDULE_CUSTOM_COLORS: string[] = [
  '#E3F2FD', '#D4ECFA', '#DCE3FA', '#E8EAF6', '#EDE7F6', '#F3E5F5',
  '#F8D9C6', '#FCE4EC', '#F3D0D6', '#FFF3E0', '#FAF2D3', '#F6E1BB',
  '#F1F8E9', '#E0F2F1', '#DCEBDD', '#CFEEE9', '#E0F7FA', '#E9E9E9'
];

export class ScheduleAppearance {
  palette: string = 'classic';
  customColors: Record<string, string> = {};
  lightBackground: string = '';
  backgroundImage: string = '';
  style: ScheduleStyle = new ScheduleStyle();

  static defaultAppearance(): ScheduleAppearance {
    return new ScheduleAppearance();
  }

  static boolValue(value: Object | null | undefined, fallback: boolean): boolean {
    if (typeof value === 'boolean') {
      return value as boolean;
    }
    return fallback;
  }

  static numberValue(value: Object | null | undefined, fallback: number, min: number, max: number): number {
    if (typeof value !== 'number') {
      return fallback;
    }
    const n = value as number;
    if (isNaN(n) || !isFinite(n)) {
      return fallback;
    }
    return Math.max(min, Math.min(max, n));
  }

  static isValidPalette(id: string): boolean {
    for (const p of SCHEDULE_PALETTES) {
      if (p.id === id) {
        return true;
      }
    }
    return false;
  }

  static fromJson(raw: string): ScheduleAppearance {
    const appearance = new ScheduleAppearance();
    if (raw.length === 0) {
      return appearance;
    }
    try {
      const parsed = JSON.parse(raw) as Object;
      if (parsed === null || parsed === undefined || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return appearance;
      }
      const map = parsed as Record<string, Object>;
      const palette = map['palette'];
      if (typeof palette === 'string' && ScheduleAppearance.isValidPalette(palette as string)) {
        appearance.palette = palette as string;
      }
      const bg = map['lightBackground'];
      if (typeof bg === 'string' && /^#[0-9A-Fa-f]{6}$/.test(bg as string)) {
        appearance.lightBackground = bg as string;
      }
      const image = map['backgroundImage'];
      if (typeof image === 'string' && (image as string).length > 0) {
        appearance.backgroundImage = image as string;
      }
      const custom = map['customColors'];
      if (custom !== null && custom !== undefined && typeof custom === 'object' && !Array.isArray(custom)) {
        const cm = custom as Record<string, Object>;
        for (const key of Object.keys(cm)) {
          const val = cm[key];
          if (typeof val === 'string' && /^#[0-9A-Fa-f]{6}$/.test(val as string)) {
            appearance.customColors[key] = (val as string).toUpperCase();
          }
        }
      }
      appearance.style = ScheduleStyle.fromJson(map['style']);
    } catch (e) {
      return new ScheduleAppearance();
    }
    return appearance;
  }

  toJson(): string {
    const obj: Record<string, Object> = {};
    obj['version'] = 1;
    obj['palette'] = this.palette;
    obj['lightBackground'] = this.lightBackground;
    obj['backgroundImage'] = this.backgroundImage;
    obj['style'] = this.style.toJson() as Object;
    const custom: Record<string, Object> = {};
    for (const key of Object.keys(this.customColors)) {
      custom[key] = this.customColors[key];
    }
    obj['customColors'] = custom as Object;
    return JSON.stringify(obj);
  }

  canvasColor(): string {
    return this.lightBackground.length > 0 ? this.lightBackground : '#F7F6FA';
  }

  hasBackgroundImage(): boolean {
    return this.backgroundImage.length > 0;
  }

  visibleWeekdays(): number[] {
    const days: number[] = [1, 2, 3, 4, 5];
    if (this.style.showSaturday) {
      days.push(6);
    }
    if (this.style.showSunday) {
      days.push(7);
    }
    return days;
  }

  paletteColors(): string[] {
    for (const p of SCHEDULE_PALETTES) {
      if (p.id === this.palette) {
        return p.colors;
      }
    }
    return CLASSIC_BG;
  }

  paletteForegrounds(): string[] {
    if (this.palette === 'ocean') {
      return OCEAN_FG;
    }
    if (this.palette === 'sunset') {
      return SUNSET_FG;
    }
    return CLASSIC_FG;
  }

  paletteLabel(): string {
    for (const p of SCHEDULE_PALETTES) {
      if (p.id === this.palette) {
        return p.label;
      }
    }
    return '经典浅彩';
  }

  private static luminance(hex: string): number {
    const h = hex.replace('#', '');
    if (h.length !== 6) {
      return 1;
    }
    const r = parseInt(h.substring(0, 2), 16) / 255;
    const g = parseInt(h.substring(2, 4), 16) / 255;
    const b = parseInt(h.substring(4, 6), 16) / 255;
    const toLinear = (c: number): number => c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b);
  }

  cellColors(slot: number, nonCurrent: boolean): ScheduleCellColor {
    const index = ((slot % 15) + 15) % 15;
    if (nonCurrent) {
      const bg = '#E4E7EC';
      return new ScheduleCellColor(bg, '#5E6875', this.style.borderUsesCourseColor ? '#D5DAE1' : '#D5DAE1');
    }
    const custom = this.customColors[`${index}`];
    let bg = '';
    let fg = '';
    if (custom !== undefined && custom.length > 0) {
      bg = custom;
      fg = ScheduleAppearance.luminance(bg) > 0.179 ? '#1A1C1E' : '#FFFFFF';
    } else {
      const bgs = this.paletteColors();
      const fgs = this.paletteForegrounds();
      bg = bgs[index];
      fg = fgs[index];
    }
    const border = this.style.borderUsesCourseColor ? fg : '#D5DAE1';
    return new ScheduleCellColor(bg, fg, border);
  }

  /** 预览用：返回某个槽位当前的背景色。 */
  slotBackground(slot: number): string {
    const index = ((slot % 15) + 15) % 15;
    const custom = this.customColors[`${index}`];
    if (custom !== undefined && custom.length > 0) {
      return custom;
    }
    return this.paletteColors()[index];
  }
}