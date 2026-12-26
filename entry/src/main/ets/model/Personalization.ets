/** 底部导航栏与首页常用功能的元数据。 */
export class NavTabInfo {
  id: string = '';
  label: string = '';
  fixed: boolean = false;

  constructor(id: string, label: string, fixed: boolean) {
    this.id = id;
    this.label = label;
    this.fixed = fixed;
  }
}

export class NavTabSetting {
  id: string = '';
  visible: boolean = true;

  constructor(id: string, visible: boolean = true) {
    this.id = id;
    this.visible = visible;
  }
}

/** 固定可用的页签清单：首页与「我的」必须显示，其余可自由勾选/隐藏。 */
export const NAV_TAB_INFOS: NavTabInfo[] = [
  new NavTabInfo('home', '首页', true),
  new NavTabInfo('schedule', '课表', false),
  new NavTabInfo('apps', '应用', false),
  new NavTabInfo('map', '地图', false),
  new NavTabInfo('profile', '我的', true)
];

/** 首页「常用功能」默认展示的 5 个快捷入口。 */
export const DEFAULT_HOME_SHORTCUTS: string[] = [
  'feature.classroom.usage',
  'feature.academic.grades',
  'feature.academic.exams',
  'feature.academic.calendar',
  'feature.portal.notices'
];

export const MAX_HOME_SHORTCUTS: number = 5;