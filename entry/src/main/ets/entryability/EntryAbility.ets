import { AbilityConstant, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Prefs } from '../common/Prefs';
import { HttpClient } from '../common/HttpClient';
import { AuthService } from '../services/AuthService';
import { CourseReminderService } from '../services/CourseReminderService';
import { ScheduleStore } from '../services/ScheduleStore';
import { ThemeService } from '../services/ThemeService';
import { WidgetUpdater } from '../services/WidgetUpdater';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    Prefs.init(this.context);
    ThemeService.init(this.context);
    HttpClient.restoreJar();
    CourseReminderService.setContext(this.context);
    ScheduleStore.onChanged = () => {
      WidgetUpdater.refreshAll(this.context);
    };
    AppStorage.setOrCreate('isLoggedIn', AuthService.isLoggedIn());
    CourseReminderService.refresh();
    WidgetUpdater.refreshAll(this.context);
    this.kickSessionEnsure();
  }

  /** 启动/回前台时在后台静默校验并续期统一身份会话；不阻塞首屏，失败也不改本地登录状态。 */
  private kickSessionEnsure(): void {
    if (!AuthService.isLoggedIn()) {
      return;
    }
    AuthService.ensureSession().then((res) => {
      hilog.info(DOMAIN, 'MyCHU', 'foreground session ensure outcome=%{public}s ok=%{public}d',
        res.outcome, res.ok ? 1 : 0);
    }).catch(() => {
      hilog.info(DOMAIN, 'MyCHU', 'foreground session ensure exception');
    });
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });

    try {
      ThemeService.applyColorMode(this.context, ThemeService.loadMode());
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to apply colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    ThemeService.onConfigurationUpdate(newConfig);
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
    CourseReminderService.refresh();
    WidgetUpdater.refreshAll(this.context);
    this.kickSessionEnsure();
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}