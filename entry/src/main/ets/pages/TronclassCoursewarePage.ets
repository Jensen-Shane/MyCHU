import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { AuthService } from '../services/AuthService';
import { WebAuthGuard } from '../services/WebAuthGuard';
import {
  CourseOnlineAuthError,
  CourseOnlineService,
  OnlineCourse
} from '../services/CourseOnlineService';

const TAG: string = 'MyCHU';
const AUTH_EXPIRED_MSG: string = '统一身份认证登录已过期，请回到「我的」页重新登录后再试。';
const AUTO_LOAD_PAGES: number = 5;
const PAGE_SIZE: number = 20;

/**
 * 对齐原版 TronclassPage（畅课课件下载）：课程列表 + 搜索 + 自动分批加载。
 * 隐藏 WebView 带统一身份 Cookie 走完畅课 CAS 后，原生 HttpClient 调 /api/my-courses。
 */
@Entry
@Component
struct TronclassCoursewarePage {
  @State loading: boolean = true;
  @State errorText: string = '';
  @State courses: OnlineCourse[] = [];
  @State page: number = 1;
  @State pages: number = 1;
  @State loadingMore: boolean = false;
  @State loadMoreError: string = '';
  @State query: string = '';
  @State webActive: boolean = false;
  private ctl: webview.WebviewController = new webview.WebviewController();
  private loginUrl: string = CourseOnlineService.loginUrl();
  private bootstrapHandled: boolean = false;
  private authRetried: boolean = false;
  private authGuard: WebAuthGuard = new WebAuthGuard();

  aboutToAppear(): void {
    this.startBootstrap();
  }

  private safeUrl(raw: string): string {
    let u = raw;
    const hash = u.indexOf('#');
    if (hash >= 0) {
      u = u.substring(0, hash);
    }
    const q = u.indexOf('?');
    if (q >= 0) {
      u = u.substring(0, q);
    }
    return u;
  }

  private async startBootstrap(): Promise<void> {
    this.loading = true;
    this.errorText = '';
    this.loadMoreError = '';
    this.bootstrapHandled = false;
    this.authGuard.reset();
    const ensure = await AuthService.ensureWebSession();
    if (!ensure.ok) {
      this.loading = false;
      this.errorText = ensure.message;
      this.authGuard.promptIfNeeded(ensure);
      return;
    }
    if (this.webActive) {
      try {
        this.ctl.loadUrl(this.loginUrl);
      } catch (e) {
        this.loading = false;
        this.errorText = '会话刷新失败，请返回重试。';
      }
    } else {
      this.webActive = true;
    }
  }

  private async recoverBootstrapAuth(): Promise<void> {
    if (this.authGuard.isRunning()) {
      return;
    }
    this.bootstrapHandled = true;
    const res = await this.authGuard.recover(() => {
      this.errorText = '';
      this.loading = true;
      this.bootstrapHandled = false;
      this.webActive = true;
      try {
        this.ctl.loadUrl(this.loginUrl);
      } catch (e) {
        this.loading = false;
        this.errorText = '会话刷新失败，请返回重试。';
      }
    });
    if (!res.ok) {
      this.loading = false;
      this.errorText = res.message;
      this.authGuard.promptIfNeeded(res);
    }
  }

  private onBootstrapPageEnd(url: string): void {
    hilog.info(0x0000, TAG, 'online cas end %{public}s', this.safeUrl(url));
    if (url.indexOf('://ids.chd.edu.cn') >= 0 || url.indexOf('://identity.chd.edu.cn') >= 0) {
      this.recoverBootstrapAuth();
      return;
    }
    if (this.bootstrapHandled) {
      return;
    }
    if (url.indexOf('://course-online.chd.edu.cn') < 0) {
      return;
    }
    let cookie = '';
    try {
      cookie = webview.WebCookieManager.fetchCookieSync('https://course-online.chd.edu.cn');
    } catch (e) {
      hilog.info(0x0000, TAG, 'online cas cookie read err %{public}s', JSON.stringify(e));
    }
    if (!CourseOnlineService.importCookies(cookie)) {
      hilog.info(0x0000, TAG, 'online cas cookie not ready len=%{public}d', cookie.length);
      return;
    }
    this.bootstrapHandled = true;
    this.authGuard.markHealthy();
    hilog.info(0x0000, TAG, 'online cas ok cookieLen=%{public}d', cookie.length);
    this.loadFirstPage();
  }

  private async loadFirstPage(): Promise<void> {
    try {
      const result = await CourseOnlineService.fetchCoursesPage(1, PAGE_SIZE);
      this.courses = CourseOnlineService.sortCourses(result.courses);
      this.page = 1;
      this.pages = result.pages;
      this.loading = false;
      this.errorText = '';
      this.authRetried = false;
      hilog.info(0x0000, TAG, 'online courses page=1 count=%{public}d pages=%{public}d',
        this.courses.length, this.pages);
      await this.autoLoadRemaining();
    } catch (e) {
      this.loading = false;
      if (e instanceof CourseOnlineAuthError && !this.authRetried) {
        this.authRetried = true;
        hilog.info(0x0000, TAG, 'online courses auth retry');
        this.startBootstrap();
        return;
      }
      this.errorText = e instanceof Error && e.message.length > 0 ? e.message : '课程加载失败，请检查网络后重试。';
      hilog.info(0x0000, TAG, 'online courses failed %{public}s', this.errorText);
    }
  }

  private async autoLoadRemaining(): Promise<void> {
    let current = this.page;
    while (current < this.pages && current < AUTO_LOAD_PAGES) {
      this.loadingMore = true;
      const next = current + 1;
      try {
        const result = await CourseOnlineService.fetchCoursesPage(next, PAGE_SIZE);
        const merged = this.courses.concat(result.courses);
        this.courses = CourseOnlineService.sortCourses(merged);
        this.page = next;
        this.pages = result.pages;
        current = next;
        hilog.info(0x0000, TAG, 'online courses page=%{public}d count=%{public}d pages=%{public}d',
          next, this.courses.length, this.pages);
      } catch (e) {
        this.loadMoreError = e instanceof Error && e.message.length > 0 ? e.message : '加载更多失败';
        break;
      }
    }
    this.loadingMore = false;
  }

  private async loadMore(): Promise<void> {
    if (this.loadingMore || this.loading || this.page >= this.pages) {
      return;
    }
    this.loadingMore = true;
    this.loadMoreError = '';
    const next = this.page + 1;
    try {
      const result = await CourseOnlineService.fetchCoursesPage(next, PAGE_SIZE);
      this.courses = CourseOnlineService.sortCourses(this.courses.concat(result.courses));
      this.page = next;
      this.pages = result.pages;
    } catch (e) {
      this.loadMoreError = e instanceof Error && e.message.length > 0 ? e.message : '加载更多失败';
    }
    this.loadingMore = false;
  }

  private filteredCourses(): OnlineCourse[] {
    const q = this.query.trim().toLowerCase();
    if (q.length === 0) {
      return this.courses;
    }
    return this.courses.filter((course: OnlineCourse) => {
      if (course.chineseName.toLowerCase().indexOf(q) >= 0 ||
        course.courseCode.toLowerCase().indexOf(q) >= 0) {
        return true;
      }
      for (const name of course.instructorNames) {
        if (name.toLowerCase().indexOf(q) >= 0) {
          return true;
        }
      }
      return false;
    });
  }

  private openCourse(course: OnlineCourse): void {
    router.pushUrl({
      url: 'pages/CoursewareFilesPage',
      params: { courseId: course.id, courseName: course.chineseName }
    });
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
      Text('畅课课件下载')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text(this.loading ? '加载中' : '刷新')
        .fontSize(12)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
        .borderRadius(14)
        .onClick(() => {
          if (!this.loading) {
            this.authRetried = false;
            this.startBootstrap();
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 16, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private errorState() {
    Column({ space: 14 }) {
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
          this.authRetried = false;
          this.startBootstrap();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private loadingState() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(42)
        .height(42)
        .color(AppColor.seed)
      Text('正在登录畅课并加载课程…')
        .fontSize(14)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private courseRow(course: OnlineCourse) {
    Row() {
      Column({ space: 4 }) {
        Text(course.chineseName.length > 0 ? course.chineseName : course.name)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (course.instructorNames.length > 0) {
          Text(course.instructorNames.join('、'))
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('›')
        .fontSize(24)
        .fontColor(AppColor.textTertiary)
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 14, bottom: 14 })
    .backgroundColor(AppColor.card)
    .borderRadius(14)
    .onClick(() => {
      this.openCourse(course);
    })
  }

  @Builder
  private contentView() {
    Column() {
      this.headerBar()
      if (this.loading && this.courses.length === 0) {
        this.loadingState()
      } else if (this.errorText.length > 0 && this.courses.length === 0) {
        this.errorState()
      } else if (this.courses.length === 0) {
        Column({ space: 12 }) {
          Text('暂无课程')
            .fontSize(15)
            .fontColor(AppColor.textSecondary)
          Button('刷新')
            .fontSize(14)
            .height(36)
            .backgroundColor(AppColor.brandLight)
            .fontColor(AppColor.seed)
            .onClick(() => {
              this.startBootstrap();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        TextInput({ placeholder: '搜索课程或教师', text: this.query })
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
          })

        if (this.filteredCourses().length === 0) {
          Column({ space: 10 }) {
            Text('没有匹配的课程')
              .fontSize(15)
              .fontColor(AppColor.textSecondary)
            if (this.page < this.pages) {
              Button(this.loadingMore ? '加载中…' : '加载更多')
                .fontSize(13)
                .height(34)
                .backgroundColor(AppColor.brandLight)
                .fontColor(AppColor.seed)
                .onClick(() => {
                  this.loadMore();
                })
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            ForEach(this.filteredCourses(), (course: OnlineCourse) => {
              ListItem() {
                this.courseRow(course)
              }
            }, (course: OnlineCourse, idx: number) => `${course.id}-${idx}`)
            ListItem() {
              Column({ space: 6 }) {
                if (this.loadingMore) {
                  Row({ space: 8 }) {
                    LoadingProgress()
                      .width(18)
                      .height(18)
                      .color(AppColor.seed)
                    Text('正在加载更多课程…')
                      .fontSize(12)
                      .fontColor(AppColor.textSecondary)
                  }
                } else if (this.loadMoreError.length > 0) {
                  Button('加载失败，点击重试')
                    .fontSize(12)
                    .height(32)
                    .backgroundColor(AppColor.brandLight)
                    .fontColor(AppColor.seed)
                    .onClick(() => {
                      this.loadMore();
                    })
                } else if (this.page < this.pages) {
                  Button('加载更多')
                    .fontSize(12)
                    .height(32)
                    .backgroundColor(AppColor.brandLight)
                    .fontColor(AppColor.seed)
                    .onClick(() => {
                      this.loadMore();
                    })
                } else {
                  Text(`已显示全部 ${this.filteredCourses().length} 门课程`)
                    .fontSize(12)
                    .fontColor(AppColor.textTertiary)
                }
              }
              .width('100%')
              .padding({ top: 8, bottom: 18 })
            }
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.contentView()
      if (this.webActive) {
        Web({ src: this.loginUrl, controller: this.ctl })
          .width(1)
          .height(1)
          .opacity(0)
          .position({ x: 0, y: 0 })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .onPageEnd((event) => {
            this.onBootstrapPageEnd(event.url);
          })
          .onErrorReceive((event) => {
            if (!event.request.isMainFrame()) {
              return;
            }
            const code = event.error.getErrorCode();
            if (code === -3) {
              return;
            }
            hilog.info(0x0000, TAG, 'online cas error code=%{public}d', code);
            if (!this.bootstrapHandled) {
              this.loading = false;
              this.errorText = '畅课登录失败，请检查网络后重试。';
            }
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}