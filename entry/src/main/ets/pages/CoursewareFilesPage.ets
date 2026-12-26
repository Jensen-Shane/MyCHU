import { router, promptAction } from '@kit.ArkUI';
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import {
  CourseOnlineAuthError,
  CourseOnlineService,
  CoursewareFile,
  DownloadedCourseware,
  fileTypeOf,
  mimeOfFile
} from '../services/CourseOnlineService';

const TAG: string = 'MyCHU';
const FILTERS: string[] = ['全部', 'PDF', 'PPT', 'Word', 'Excel', '视频', '其他'];
const VISIBLE_STEP: number = 20;

/**
 * 对齐原版 _CoursewareFilesPage：课程课件列表 + 搜索 + 类型筛选 + 应用内下载/打开。
 */
@Entry
@Component
struct CoursewareFilesPage {
  @State courseId: string = '';
  @State courseName: string = '课程课件';
  @State loading: boolean = true;
  @State errorText: string = '';
  @State files: CoursewareFile[] = [];
  @State query: string = '';
  @State filter: string = '全部';
  @State visibleCount: number = VISIBLE_STEP;
  @State downloadingFileId: string = '';
  @State downloadPercent: number = 0;
  @State downloadedPaths: Record<string, string> = {};

  aboutToAppear(): void {
    try {
      const params = router.getParams() as Record<string, Object>;
      const id = params['courseId'];
      const name = params['courseName'];
      if (typeof id === 'string') {
        this.courseId = id;
      }
      if (typeof name === 'string' && name.length > 0) {
        this.courseName = name;
      }
    } catch (e) {
      this.courseId = '';
    }
    this.loadFiles();
  }

  private async loadFiles(): Promise<void> {
    if (this.courseId.length === 0) {
      this.loading = false;
      this.errorText = '课程信息无效，请返回重试。';
      return;
    }
    this.loading = true;
    this.errorText = '';
    this.files = [];
    this.visibleCount = VISIBLE_STEP;
    try {
      const result = await CourseOnlineService.fetchCoursewareFiles(this.courseId);
      this.files = result;
      const ctx = getContext(this) as common.UIAbilityContext;
      const paths: Record<string, string> = {};
      let existing = 0;
      for (const file of result) {
        const path = CourseOnlineService.localPath(ctx, this.courseId, file);
        if (CourseOnlineService.fileExists(path)) {
          paths[file.fileId] = path;
          existing++;
        }
      }
      this.downloadedPaths = paths;
      hilog.info(0x0000, TAG, 'online files course=%{public}s count=%{public}d existing=%{public}d',
        this.courseId, result.length, existing);
    } catch (e) {
      if (e instanceof CourseOnlineAuthError) {
        this.errorText = '畅课会话已失效，请返回上一页刷新课程列表后再试。';
      } else {
        this.errorText = e instanceof Error && e.message.length > 0 ? e.message : '课件加载失败，请检查网络后重试。';
      }
      hilog.info(0x0000, TAG, 'online files failed %{public}s', this.errorText);
    }
    this.loading = false;
  }

  private filteredFiles(): CoursewareFile[] {
    const q = this.query.trim().toLowerCase();
    return this.files.filter((file: CoursewareFile) => {
      const queryOk = q.length === 0 || file.name.toLowerCase().indexOf(q) >= 0;
      const typeOk = this.filter === '全部' || fileTypeOf(file) === this.filter;
      return queryOk && typeOk;
    });
  }

  private isDownloaded(file: CoursewareFile): boolean {
    const path = this.downloadedPaths[file.fileId];
    return path !== undefined && path.length > 0;
  }

  private onFileAction(file: CoursewareFile): void {
    if (this.isDownloaded(file)) {
      this.openFile(file);
      return;
    }
    if (this.downloadingFileId.length > 0) {
      promptAction.showToast({ message: '请等待当前课件下载完成' });
      return;
    }
    this.downloadFile(file);
  }

  private async downloadFile(file: CoursewareFile): Promise<void> {
    this.downloadingFileId = file.fileId;
    this.downloadPercent = 0;
    hilog.info(0x0000, TAG, 'online download start file=%{public}s upload=%{public}s',
      file.fileId, file.uploadId);
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const result: DownloadedCourseware = await CourseOnlineService.downloadCourseware(ctx, this.courseId, file,
        (received: number, total: number) => {
          if (this.downloadingFileId !== file.fileId) {
            return;
          }
          if (total > 0) {
            const pct = Math.min(100, Math.floor(received * 100 / total));
            if (pct !== this.downloadPercent) {
              this.downloadPercent = pct;
            }
          }
        });
      const next: Record<string, string> = {};
      for (const key of Object.keys(this.downloadedPaths)) {
        next[key] = this.downloadedPaths[key];
      }
      next[file.fileId] = result.path;
      this.downloadedPaths = next;
      hilog.info(0x0000, TAG, 'online download ok file=%{public}s size=%{public}d',
        file.fileId, file.size);
      promptAction.showToast({ message: '已下载，点击「打开」查看' });
    } catch (e) {
      const msg = e instanceof Error && e.message.length > 0 ? e.message : '下载失败，请稍后重试';
      hilog.info(0x0000, TAG, 'online download failed file=%{public}s msg=%{public}s', file.fileId, msg);
      promptAction.showToast({ message: msg });
    }
    if (this.downloadingFileId === file.fileId) {
      this.downloadingFileId = '';
      this.downloadPercent = 0;
    }
  }

  private openFile(file: CoursewareFile): void {
    const path = this.downloadedPaths[file.fileId];
    if (path === undefined || path.length === 0) {
      return;
    }
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const uri = fileUri.getUriFromPath(path);
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: uri,
        type: mimeOfFile(file.name),
        flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
      };
      ctx.startAbility(want).then(() => {
        hilog.info(0x0000, TAG, 'online open requested file=%{public}s', file.fileId);
      }).catch((err: Object) => {
        hilog.info(0x0000, TAG, 'online open failed %{public}s', JSON.stringify(err));
        promptAction.showToast({ message: '无法打开文件，请安装支持该格式的应用。' });
      });
    } catch (e) {
      promptAction.showToast({ message: '无法打开文件，请安装支持该格式的应用。' });
    }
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
      Text(this.courseName)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(this.loading ? '加载中' : '刷新')
        .fontSize(12)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(14)
        .onClick(() => {
          if (!this.loading && this.downloadingFileId.length === 0) {
            this.loadFiles();
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private stateView() {
    Column({ space: 14 }) {
      if (this.loading) {
        LoadingProgress()
          .width(42)
          .height(42)
          .color(AppColor.seed)
        Text('正在加载课件…')
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
      } else if (this.errorText.length > 0) {
        Text('⚠')
          .fontSize(34)
          .fontColor(AppColor.warning)
        Text(this.errorText)
          .fontSize(14)
          .fontColor(AppColor.textSecondary)
          .textAlign(TextAlign.Center)
          .lineHeight(21)
          .padding({ left: 28, right: 28 })
        Button('重新加载')
          .fontSize(14)
          .height(38)
          .backgroundColor(AppColor.seed)
          .fontColor(Color.White)
          .onClick(() => {
            this.loadFiles();
          })
      } else {
        Text('该课程暂无课件')
          .fontSize(15)
          .fontColor(AppColor.textSecondary)
        Button('刷新')
          .fontSize(14)
          .height(36)
          .backgroundColor(AppColor.brandLight)
          .fontColor(AppColor.seed)
          .onClick(() => {
            this.loadFiles();
          })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private fileRow(file: CoursewareFile) {
    Row() {
      Column({ space: 5 }) {
        Text(file.name)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${file.sizeLabel} · ${file.activityTitle.length > 0 ? file.activityTitle : '课程资料'}`)
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.downloadingFileId === file.fileId) {
        Row({ space: 5 }) {
          Progress({ value: this.downloadPercent, total: 100, type: ProgressType.Ring })
            .width(20)
            .height(20)
            .color(AppColor.seed)
            .backgroundColor('rgba(10,92,173,0.15)')
          Text(`${this.downloadPercent}%`)
            .fontSize(11)
            .fontColor(AppColor.seed)
        }
        .margin({ left: 10 })
      } else if (this.isDownloaded(file)) {
        Text('打开')
          .fontSize(12)
          .fontColor(AppColor.seed)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(AppColor.brandLight)
          .borderRadius(14)
          .margin({ left: 10 })
          .onClick(() => {
            this.onFileAction(file);
          })
      } else {
        Text('下载')
          .fontSize(12)
          .fontColor(Color.White)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(AppColor.seed)
          .borderRadius(14)
          .margin({ left: 10 })
          .onClick(() => {
            this.onFileAction(file);
          })
      }
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(AppColor.card)
    .borderRadius(14)
  }

  @Builder
  private chip(label: string) {
    Text(label)
      .fontSize(12)
      .fontColor(this.filter === label ? Color.White : AppColor.textSecondary)
      .backgroundColor(this.filter === label ? AppColor.seed : AppColor.card)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(14)
      .margin({ right: 6 })
      .onClick(() => {
        this.filter = label;
        this.visibleCount = VISIBLE_STEP;
      })
  }

  build() {
    Column() {
      this.headerBar()
      if (this.loading && this.files.length === 0) {
        this.stateView()
      } else if (this.errorText.length > 0 && this.files.length === 0) {
        this.stateView()
      } else if (this.files.length === 0) {
        this.stateView()
      } else {
        TextInput({ placeholder: '搜索文件名', text: this.query })
          .width('100%')
          .height(42)
          .fontSize(15)
          .fontColor(AppColor.text)
          .placeholderColor(AppColor.textTertiary)
          .backgroundColor(AppColor.card)
          .borderRadius(12)
          .padding({ left: 14, right: 14 })
          .margin({ left: 16, right: 16, top: 8, bottom: 6 })
          .onChange((value: string) => {
            this.query = value;
            this.visibleCount = VISIBLE_STEP;
          })

        Scroll() {
          Row() {
            ForEach(FILTERS, (label: string) => {
              this.chip(label)
            }, (label: string) => label)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .padding({ left: 16, right: 10, bottom: 4 })

        if (this.filteredFiles().length === 0) {
          Column() {
            Text('没有匹配的课件')
              .fontSize(15)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            ForEach(this.filteredFiles().slice(0, this.visibleCount), (file: CoursewareFile) => {
              ListItem() {
                this.fileRow(file)
              }
            }, (file: CoursewareFile, idx: number) => `${file.fileId}-${idx}`)
            ListItem() {
              Column({ space: 8 }) {
                if (this.visibleCount < this.filteredFiles().length) {
                  Button('显示更多')
                    .fontSize(12)
                    .height(32)
                    .backgroundColor(AppColor.brandLight)
                    .fontColor(AppColor.seed)
                    .onClick(() => {
                      this.visibleCount += VISIBLE_STEP;
                    })
                }
                Text(`已显示 ${Math.min(this.visibleCount, this.filteredFiles().length)} / ${this.filteredFiles().length} 项`)
                  .fontSize(12)
                  .fontColor(AppColor.textTertiary)
              }
              .width('100%')
              .padding({ top: 6, bottom: 18 })
            }
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, top: 4 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}