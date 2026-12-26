import { promptAction, router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';
import { ChaoxingService, ChaoxingSessionInfo } from '../services/ChaoxingService';

function formatBytes(bytes: number): string {
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

/**
 * 学习通设置：当前账号、重新登录、本地缓存、清理缓存、退出登录（不影响校园账号）。
 */
@Entry
@Component
struct ChaoxingSettingsPage {
  @State accountLabel: string = '未登录';
  @State cacheLabel: string = '0 B';
  @State busy: boolean = false;

  aboutToAppear(): void {
    this.refreshState();
  }

  onPageShow(): void {
    this.refreshState();
  }

  private refreshState(): void {
    const info: ChaoxingSessionInfo | null = ChaoxingService.sessionInfo();
    if (info === null) {
      this.accountLabel = '未登录';
    } else if (info.displayName.length > 0) {
      this.accountLabel = info.displayName;
    } else {
      this.accountLabel = `UID ${info.uid}`;
    }
    this.cacheLabel = formatBytes(ChaoxingService.cacheSizeBytes());
  }

  private confirmLogin(): void {
    AlertDialog.show({
      title: '登录学习通',
      message: '将在超星官方网页完成登录。MyCHU 只在本机保存维持登录所需的会话，用于读取课程、作业、考试与通知，不保存账号密码，也不上传学业数据。',
      autoCancel: false,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '同意并继续',
        action: () => {
          router.pushUrl({ url: 'pages/ChaoxingLoginPage' });
        }
      }
    });
  }

  private clearCache(): void {
    if (this.busy) {
      return;
    }
    this.busy = true;
    ChaoxingService.clearCache();
    this.refreshState();
    this.busy = false;
    promptAction.showToast({ message: '缓存已清理', duration: 1600 });
  }

  private confirmLogout(): void {
    if (this.busy) {
      return;
    }
    AlertDialog.show({
      title: '退出学习通',
      message: '退出后会清除本机保存的学习通会话与缓存，不影响校园账号。',
      autoCancel: false,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '退出登录',
        action: () => {
          this.signOut();
        }
      }
    });
  }

  private async signOut(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    await ChaoxingService.logout();
    ChaoxingService.clearCache();
    this.busy = false;
    promptAction.showToast({ message: '已退出学习通', duration: 1600 });
    router.back();
  }

  @Builder
  private headerBar() {
    Row() {
      Text('‹')
        .fontSize(30)
        .fontColor(AppColor.text)
        .width(36)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          router.back();
        })
      Text('学习通设置')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private sectionTitle(label: string) {
    Text(label)
      .fontSize(13)
      .fontColor(AppColor.textSecondary)
      .width('100%')
      .padding({ left: 4, top: 4, bottom: 6 })
  }

  @Builder
  private row(label: string, value: string, onClick: () => void, danger: boolean) {
    Row({ space: 10 }) {
      Text(label)
        .fontSize(15)
        .fontColor(danger ? '#D94848' : AppColor.text)
        .layoutWeight(1)
      if (value.length > 0) {
        Text(value)
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '55%' })
      }
      if (!danger && value.length === 0) {
        Text('›')
          .fontSize(20)
          .fontColor(AppColor.textTertiary)
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 14, right: 14 })
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
    .onClick(() => {
      onClick();
    })
  }

  build() {
    Column() {
      this.headerBar()
      Scroll() {
        Column({ space: 10 }) {
          this.sectionTitle('账号')
          this.row('当前账号', this.accountLabel, () => {
          }, false)
          this.row('重新登录', '', () => {
            this.confirmLogin();
          }, false)

          Blank().height(10)
          this.sectionTitle('存储')
          this.row('本地缓存', this.cacheLabel, () => {
          }, false)
          this.row('清理缓存', '', () => {
            this.clearCache();
          }, false)

          Blank().height(10)
          this.row('退出登录', '', () => {
            this.confirmLogout();
          }, true)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 24 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}