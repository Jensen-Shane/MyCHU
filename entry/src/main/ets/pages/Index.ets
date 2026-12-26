import { hdsMaterial, HdsTabs, HdsTabsController } from '@kit.UIDesignKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Endpoints } from '../common/Endpoints';
import { AppColor } from '../common/Theme';
import { AppIcons } from '../common/AppIcons';
import { NavTabSetting } from '../model/Personalization';
import { PersonalizationStore } from '../services/PersonalizationStore';
import { AuthService, SessionEnsureOutcome } from '../services/AuthService';
import { MobileCampusService, TokenExchangeResult } from '../services/MobileCampusService';
import { HomeView } from '../views/HomeView';
import { ScheduleView } from '../views/ScheduleView';
import { AppsView } from '../views/AppsView';
import { ProfileView } from '../views/ProfileView';
import { CampusMapView } from './CampusMapPage';

const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0.6778.200 Mobile Safari/537.36';

function extractMobileCode(urlText: string): string {
  const m = /[#?&]mobile_code=([^&#]+)/.exec(urlText);
  if (m === null || m.length < 2) {
    return '';
  }
  try {
    return decodeURIComponent(m[1]).trim();
  } catch (e) {
    return m[1].trim();
  }
}

@Entry
@Component
struct Index {
  @StorageLink('mainTab') currentTab: number = 0;
  @StorageLink('isLoggedIn') isLoggedIn: boolean = false;
  @StorageLink('navTabsRevision') @Watch('onNavTabsChanged') navTabsRevision: number = 0;
  @StorageLink('appearanceRevision') @Watch('onAppearanceChanged') appearanceRevision: number = 0;
  @StorageLink('accountRevision') @Watch('onAccountChanged') accountRevision: number = 0;
  @State navTabs: NavTabSetting[] = PersonalizationStore.loadNavTabs();
  @State treeKey: number = 0;
  @State showNameRepairWeb: boolean = false;
  @State nameRepairUrl: string = Endpoints.idsMobileCallbackLogin;
  private tabsController: HdsTabsController = new HdsTabsController();
  private suppressTabChange: boolean = false;
  private nameRepairController: webview.WebviewController = new webview.WebviewController();
  private nameRepairBusy: boolean = false;
  private nameRepairPolling: boolean = false;
  private nameRepairStartedAt: number = 0;
  private nameRepairTimer: number = -1;
  private nameRepairPhase: string = '';
  private nameRepairGen: number = 0;
  private nameRepairStarting: boolean = false;
  private lastSessionEnsureAt: number = 0;

  aboutToAppear(): void {
    this.ensureValidTab();
    this.repairAccountName();
    this.kickSessionEnsure();
  }

  /** 首页显示/回前台时节流触发会话续期；自动恢复后顺延一次姓名补全。 */
  private kickSessionEnsure(): void {
    if (!AuthService.isLoggedIn()) {
      return;
    }
    const now = Date.now();
    if (now - this.lastSessionEnsureAt < 15000) {
      return;
    }
    this.lastSessionEnsureAt = now;
    AuthService.ensureSession().then((res) => {
      if (res.ok && res.outcome === SessionEnsureOutcome.RECOVERED) {
        hilog.info(0x0000, 'MyCHU', 'index session auto recovered');
        setTimeout(() => {
          this.repairAccountName();
        }, 400);
      }
      if (!res.ok) {
        hilog.info(0x0000, 'MyCHU', 'index session ensure pending outcome=%{public}s', res.outcome);
      }
    }).catch(() => {
      // 后台续期失败不影响页面使用
    });
  }

  /** 旧版本曾把学号当姓名保存：启动时用已有会话尝试补全，成功后刷新首页与“我的”。 */
  private async repairAccountName(): Promise<void> {
    if (this.nameRepairBusy) {
      return;
    }
    if (!AuthService.isLoggedIn() || AuthService.hasDisplayName(AuthService.displayName())) {
      return;
    }
    this.nameRepairBusy = true;
    // 先用已保存的 Cookie 尝试门户 / 移动校园接口；同时挂一个 1x1 的隐式 WebView 读取个人中心页面。
    this.startNameRepairWeb();
    try {
      const repaired = await AuthService.repairDisplayName();
      if (repaired) {
        this.finishNameRepair();
        this.bumpAccountRevision();
      }
    } catch (e) {
      hilog.info(0x0000, 'MyCHU', 'repair account name failed');
    } finally {
      this.nameRepairBusy = false;
    }
  }

  private bumpAccountRevision(): void {
    const rev = AppStorage.get<number>('accountRevision');
    AppStorage.setOrCreate('accountRevision', (rev ?? 0) + 1);
  }

  private async startNameRepairWeb(): Promise<void> {
    if (this.showNameRepairWeb || this.nameRepairStarting) {
      return;
    }
    this.nameRepairStarting = true;
    const ensure = await AuthService.ensureWebSession();
    this.nameRepairStarting = false;
    if (!ensure.ok || this.showNameRepairWeb) {
      return;
    }
    this.nameRepairGen++;
    this.nameRepairPhase = 'mobile';
    this.nameRepairController = new webview.WebviewController();
    this.nameRepairUrl = Endpoints.idsMobileCallbackLogin;
    this.nameRepairStartedAt = Date.now();
    this.nameRepairPolling = false;
    this.showNameRepairWeb = true;
    if (this.nameRepairTimer !== -1) {
      clearTimeout(this.nameRepairTimer);
    }
    this.nameRepairTimer = setTimeout(() => {
      this.nameRepairTimer = -1;
      this.finishNameRepair();
    }, 22000);
  }

  private finishNameRepair(): void {
    if (this.nameRepairTimer !== -1) {
      clearTimeout(this.nameRepairTimer);
      this.nameRepairTimer = -1;
    }
    this.nameRepairGen++;
    this.nameRepairPhase = '';
    this.nameRepairPolling = false;
    this.showNameRepairWeb = false;
  }

  private switchNameRepairToPortal(gen: number): void {
    if (!this.showNameRepairWeb || gen !== this.nameRepairGen || this.nameRepairPhase === 'exchanging') {
      return;
    }
    this.nameRepairGen++;
    this.nameRepairPhase = 'portal';
    this.nameRepairStartedAt = Date.now();
    const url: string = `${Endpoints.idsAuthBase}/personalInfo/personCenter`;
    this.nameRepairUrl = url;
    // 同步兜底：即使 Web 的 src 动态更新没有触发重载，也主动导航一次。
    setTimeout(() => {
      try {
        if (this.showNameRepairWeb && this.nameRepairPhase === 'portal') {
          this.nameRepairController.loadUrl(url);
        }
      } catch (e) {
        // Web 尚未挂载完成时忽略
      }
    }, 160);
    hilog.info(0x0000, 'MyCHU', 'name repair fallback to person center');
  }

  private nameRepairScript(): string {
    return `(function(){try{
      var t=(document.body&&document.body.innerText)||'';
      var name='';
      var good=function(v){return /^[\\u4e00-\\u9fa5A-Za-z·]{2,12}$/.test(v)&&!/^[0-9]+$/.test(v);};
      var m=t.match(/(?:^|\\n)\\s*([\\u4e00-\\u9fa5A-Za-z·]{2,12})\\s*[·•・]\\s*20[0-9]{3,10}/);
      if(m&&good(m[1])){name=m[1];}
      if(!name){var lm=t.match(/(?:真实姓名|姓\\s*名)\\s*[:：]\\s*([\\u4e00-\\u9fa5·]{2,12})/); if(lm&&good(lm[1])){name=lm[1];}}
      if(!name){var ls=t.split('\\n'); for(var i=0;i<ls.length;i++){var line=ls[i].replace(/^\\s+|\\s+$/g,''); if(/20[0-9]{3,}/.test(line)&&/[·•・]/.test(line)){var p=line.split(/[·•・]/)[0].replace(/^\\s+|\\s+$/g,''); if(good(p)){name=p;break;}}}}
      return JSON.stringify({href:String(location.href||''),hash:String(location.hash||''),name:name});
    }catch(e){return JSON.stringify({href:'',hash:'',name:''});}})()`;
  }

  private onNameRepairPageEnd(): void {
    if (!this.showNameRepairWeb || this.nameRepairPolling) {
      return;
    }
    this.pollNameRepairPage();
  }

  private async handleNameMobileCode(gen: number, code: string): Promise<void> {
    hilog.info(0x0000, 'MyCHU', 'name repair got mobile_code len=%{public}d', code.length);
    const ex: TokenExchangeResult = await MobileCampusService.exchangeFromMobileCode(code);
    if (!this.showNameRepairWeb || gen !== this.nameRepairGen) {
      return;
    }
    let name = '';
    if (ex.ok) {
      name = await MobileCampusService.fetchUserProfileName();
    }
    if (!this.showNameRepairWeb || gen !== this.nameRepairGen) {
      return;
    }
    if (name.length > 0 && AuthService.applyDisplayName(name)) {
      hilog.info(0x0000, 'MyCHU', 'display name repaired from mobile campus profile');
      this.finishNameRepair();
      this.bumpAccountRevision();
      return;
    }
    this.nameRepairPhase = 'mobile';
    this.switchNameRepairToPortal(gen);
  }

  private async pollNameRepairPage(): Promise<void> {
    if (this.nameRepairPolling) {
      return;
    }
    this.nameRepairPolling = true;
    const gen = this.nameRepairGen;
    const phase = this.nameRepairPhase;
    const deadline = Date.now() + 9000;
    while (this.showNameRepairWeb && this.nameRepairGen === gen && this.nameRepairPhase === phase &&
      Date.now() < deadline) {
      try {
        const raw: string = await this.nameRepairController.runJavaScript(this.nameRepairScript());
        let payload: string = raw;
        if (raw.length > 0 && raw.charAt(0) === '"') {
          try {
            payload = JSON.parse(raw) as string;
          } catch (e) {
            payload = raw;
          }
        }
        const obj = JSON.parse(payload) as Record<string, Object>;
        const href = obj['href'] === undefined || obj['href'] === null ? '' : `${obj['href'] as Object}`;
        const hash = obj['hash'] === undefined || obj['hash'] === null ? '' : `${obj['hash'] as Object}`;
        const name = obj['name'] === undefined || obj['name'] === null ? '' : `${obj['name'] as Object}`;
        if (phase === 'mobile') {
          const code = extractMobileCode(`${href}${hash}`);
          if (code.length > 0) {
            this.nameRepairPhase = 'exchanging';
            this.nameRepairPolling = false;
            await this.handleNameMobileCode(gen, code);
            return;
          }
          if (href.indexOf('/authserver/login') >= 0 && Date.now() - this.nameRepairStartedAt > 3500) {
            hilog.info(0x0000, 'MyCHU', 'name repair mobile web session expired');
            this.finishNameRepair();
            return;
          }
        } else if (phase === 'portal') {
          if ((href.indexOf('/personalInfo/personCenter') >= 0 ||
            href.indexOf('/personalInfo/personalMobile/index.html') >= 0) && name.length > 0) {
            if (AuthService.applyDisplayName(name)) {
              hilog.info(0x0000, 'MyCHU', 'display name repaired from person center web');
              this.finishNameRepair();
              this.bumpAccountRevision();
              return;
            }
          }
          if (href.indexOf('/authserver/login') >= 0 && Date.now() - this.nameRepairStartedAt > 3500) {
            hilog.info(0x0000, 'MyCHU', 'name repair portal web session expired');
            this.finishNameRepair();
            return;
          }
        }
      } catch (e) {
        // 页面尚未加载完成，继续轮询
      }
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => {
          resolve();
        }, 450);
      });
    }
    if (this.showNameRepairWeb && this.nameRepairGen === gen && this.nameRepairPhase === phase &&
      phase === 'mobile') {
      this.nameRepairPolling = false;
      this.switchNameRepairToPortal(gen);
      return;
    }
    this.nameRepairPolling = false;
  }

  onAccountChanged(): void {
    this.rebuildTree();
  }

  onPageShow(): void {
    // 从二级页（登录、课表编辑等）返回时确保首页与课表按本地最新数据刷新
    const rev = AppStorage.get<number>('scheduleRevision');
    AppStorage.setOrCreate('scheduleRevision', (rev ?? 0) + 1);
    this.repairAccountName();
    this.kickSessionEnsure();
  }

  private visibleTabs(): NavTabSetting[] {
    const out: NavTabSetting[] = [];
    for (const tab of this.navTabs) {
      if (tab.visible) {
        out.push(tab);
      }
    }
    return out;
  }

  private ensureValidTab(): void {
    const tabs = this.visibleTabs();
    if (tabs.length === 0) {
      this.currentTab = 0;
      return;
    }
    if (this.currentTab < 0 || this.currentTab >= tabs.length) {
      this.currentTab = 0;
    }
  }

  private activeTabId(): string {
    const tabs = this.visibleTabs();
    if (this.currentTab >= 0 && this.currentTab < tabs.length) {
      return tabs[this.currentTab].id;
    }
    return tabs.length > 0 ? tabs[0].id : 'home';
  }

  private rebuildTree(): void {
    this.tabsController = new HdsTabsController();
    this.treeKey = this.treeKey + 1;
  }

  onNavTabsChanged(): void {
    const activeId = this.activeTabId();
    this.suppressTabChange = true;
    const next = PersonalizationStore.loadNavTabs();
    this.navTabs = next;
    const tabs = this.visibleTabs();
    let target = 0;
    for (let i = 0; i < tabs.length; i++) {
      if (tabs[i].id === activeId) {
        target = i;
        break;
      }
    }
    this.currentTab = target;
    this.rebuildTree();
    setTimeout(() => {
      this.suppressTabChange = false;
    }, 160);
  }

  onAppearanceChanged(): void {
    // 深色 / 浅色切换后重建整棵页签树，让所有组件重新读取 AppColor
    this.suppressTabChange = true;
    this.rebuildTree();
    setTimeout(() => {
      this.suppressTabChange = false;
    }, 160);
  }

  private tabBarStyle(id: string, label: string): BottomTabBarStyle {
    return new BottomTabBarStyle({
      normal: new SymbolGlyphModifier(AppIcons.tabSymbolById(id, false))
        .fontColor([AppColor.textSecondary])
        .fontSize(22),
      selected: new SymbolGlyphModifier(AppIcons.tabSymbolById(id, true))
        .fontColor([AppColor.seed])
        .fontSize(23)
    }, label)
      .labelStyle({
        selectedColor: AppColor.seed,
        unselectedColor: AppColor.textSecondary,
        font: { size: 11, weight: FontWeight.Medium }
      });
  }

  build() {
    Stack() {
      // 以 treeKey 重建 HdsTabs：切换导航配置或深浅主题时重新读取配色与页签顺序
      ForEach([this.treeKey], (key: number) => {
        // 华为 UI Design Kit HdsTabs：悬浮胶囊页签 + 系统自适应沉浸光感材质
        HdsTabs({ controller: this.tabsController, index: this.currentTab }) {
          ForEach(this.visibleTabs(), (tab: NavTabSetting) => {
            TabContent() {
              if (tab.id === 'home') {
                HomeView({ isLoggedIn: this.isLoggedIn })
              } else if (tab.id === 'schedule') {
                ScheduleView()
              } else if (tab.id === 'apps') {
                AppsView()
              } else if (tab.id === 'map') {
                CampusMapView({ showBack: false, initialFocus: '' })
              } else {
                ProfileView()
              }
            }
            .tabBar(this.tabBarStyle(tab.id, PersonalizationStore.labelFor(tab.id)))
          }, (tab: NavTabSetting) => `${tab.id}`)
        }
        .barOverlap(true)
        .barPosition(BarPosition.End)
        .vertical(false)
        .scrollable(false)
        .animationDuration(280)
        .barFloatingStyle({
          barBottomMargin: 20,
          systemMaterialEffect: {
            materialType: hdsMaterial.MaterialType.ADAPTIVE,
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          }
        })
        .onChange((index: number) => {
          if (this.suppressTabChange) {
            return;
          }
          this.currentTab = index;
        })
        .width('100%')
        .height('100%')
      }, (key: number) => `tree-${key}`)

      // 仅在旧登录态缺少姓名时启用：用已登录的 WebView 会话静默读取个人中心姓名，完成后自动隐藏。
      if (this.showNameRepairWeb) {
        Web({ src: this.nameRepairUrl, controller: this.nameRepairController })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .mixedMode(MixedMode.All)
          .userAgent(MOBILE_UA)
          .width(1)
          .height(1)
          .opacity(0.01)
          .position({ x: 0, y: 0 })
          .onPageEnd(() => {
            this.onNameRepairPageEnd();
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}