import { http } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { request } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HttpClient, HttpOptions, HttpResult } from '../common/HttpClient';

const TAG: string = 'MyCHU';
const BASE: string = 'https://course-online.chd.edu.cn';
const LOGIN_URL: string = 'https://course-online.chd.edu.cn/login?next=%2Fuser%2Findex';
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 6.0; Nexus 5 Build/MRA58N) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/141.0.0.0 Mobile Safari/537.36 TronClass/Common';
const COURSE_FIELDS: string =
  'id,name,display_name,course_code,department(id,name),instructors(id,name),second_name,start_date,end_date';

export interface OnlineCourse {
  id: string;
  name: string;
  chineseName: string;
  courseCode: string;
  instructorNames: string[];
  startDate: string;
}

export interface OnlineCoursePage {
  courses: OnlineCourse[];
  pages: number;
}

export interface CoursewareFile {
  activityId: string;
  activityTitle: string;
  courseId: string;
  fileId: string;
  uploadId: string;
  name: string;
  size: number;
  type: string;
  sizeLabel: string;
}

export interface DownloadedCourseware {
  fileId: string;
  name: string;
  path: string;
}

interface CourseConditions {
  keyword: string;
  classify_type: string;
  display_studio_list: boolean;
}

interface CourseListRequest {
  fields: string;
  page: number;
  page_size: number;
  conditions: CourseConditions;
  showScorePassedStatus: boolean;
}

export class CourseOnlineAuthError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'CourseOnlineAuthError';
  }
}

function str(value: Object | undefined | null): string {
  if (value === undefined || value === null) {
    return '';
  }
  return typeof value === 'string' ? value.trim() : value.toString().trim();
}

function intValue(value: Object | undefined | null): number {
  if (typeof value === 'number') {
    return Math.floor(value);
  }
  const n = Number(str(value));
  return Number.isFinite(n) ? Math.floor(n) : 0;
}

export function formatFileSize(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  if (bytes < 1024 * 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(1)} GB`;
}

/** 对齐原版 stripCourseEnglishName：去掉英文翻译括号和独立英文词段，保留中文课程名。 */
export function stripCourseEnglishName(value: string): string {
  let text = value.trim();
  if (text.length === 0) {
    return text;
  }
  text = text.replace(/[（(][^（）()]*[）)]/g, (segment: string) => {
    return /[A-Za-z]/.test(segment) ? ' ' : segment;
  });
  if (/[\u4e00-\u9fff]/.test(text)) {
    const parts = text.split(/\s+/).filter((part: string) => part.length > 0);
    text = parts.filter((part: string) => /[\u4e00-\u9fff]/.test(part)).join(' ');
  }
  text = text.replace(/\s+/g, ' ').trim();
  return text.length > 0 ? text : value.trim();
}

export function sanitizeFileName(name: string): string {
  let result = name.replace(/[\\/:*?"<>|]/g, '_').replace(/[\r\n\t]/g, ' ').trim();
  if (result.length > 120) {
    const dot = result.lastIndexOf('.');
    if (dot > 0 && result.length - dot <= 12) {
      result = result.substring(0, 120 - (result.length - dot)) + result.substring(dot);
    } else {
      result = result.substring(0, 120);
    }
  }
  return result.length > 0 ? result : 'courseware';
}

export function mimeOfFile(name: string): string {
  const lower = name.toLowerCase();
  if (lower.endsWith('.pdf')) {
    return 'application/pdf';
  }
  if (lower.endsWith('.pptx')) {
    return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
  }
  if (lower.endsWith('.ppt')) {
    return 'application/vnd.ms-powerpoint';
  }
  if (lower.endsWith('.docx')) {
    return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  }
  if (lower.endsWith('.doc')) {
    return 'application/msword';
  }
  if (lower.endsWith('.xlsx')) {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  }
  if (lower.endsWith('.xls') || lower.endsWith('.csv')) {
    return 'application/vnd.ms-excel';
  }
  if (/\.(mp4|m4v)$/.test(lower)) {
    return 'video/mp4';
  }
  if (lower.endsWith('.mp3')) {
    return 'audio/mpeg';
  }
  if (lower.endsWith('.zip')) {
    return 'application/zip';
  }
  return 'application/octet-stream';
}

export function fileTypeOf(file: CoursewareFile): string {
  const name = file.name.toLowerCase();
  const type = file.type.toLowerCase();
  if (name.endsWith('.pdf') || type.indexOf('pdf') >= 0) {
    return 'PDF';
  }
  if (name.endsWith('.ppt') || name.endsWith('.pptx') || type.indexOf('powerpoint') >= 0 ||
    type.indexOf('presentation') >= 0) {
    return 'PPT';
  }
  if (name.endsWith('.doc') || name.endsWith('.docx') || type.indexOf('msword') >= 0 ||
    type.indexOf('wordprocessing') >= 0) {
    return 'Word';
  }
  if (name.endsWith('.xls') || name.endsWith('.xlsx') || name.endsWith('.csv') ||
    type.indexOf('excel') >= 0 || type.indexOf('spreadsheet') >= 0) {
    return 'Excel';
  }
  if (/\.(mp4|mov|avi|wmv|flv|mkv|m4v|webm)$/.test(name) || type.startsWith('video/')) {
    return '视频';
  }
  return '其他';
}

function isAuthHtml(status: number, body: string): boolean {
  if (status === 401 || status === 403) {
    return true;
  }
  const head = body.substring(0, Math.min(200, body.length)).trim().toLowerCase();
  return head.startsWith('<!doctype html') || head.startsWith('<html');
}

function parseCookieValue(header: string, name: string): string {
  for (const raw of header.split(';')) {
    const pair = raw.trim();
    const eq = pair.indexOf('=');
    if (eq > 0 && pair.substring(0, eq).trim() === name) {
      return pair.substring(eq + 1).trim();
    }
  }
  return '';
}

export class CourseOnlineService {
  static loginUrl(): string {
    return LOGIN_URL;
  }

  /** CAS 落地 /user/index 后，把 WebView 的 course-online Cookie 导入 HttpClient。 */
  static importCookies(cookieHeader: string): boolean {
    if (cookieHeader.length === 0) {
      return false;
    }
    HttpClient.importCookieHeader(BASE, cookieHeader);
    HttpClient.saveJar();
    return parseCookieValue(cookieHeader, 'session').length > 0 ||
      parseCookieValue(cookieHeader, 'sessionid').length > 0 ||
      parseCookieValue(cookieHeader, 'session_id').length > 0;
  }

  static hasSession(): boolean {
    const header = HttpClient.getCookieHeaderForHost('course-online.chd.edu.cn');
    return parseCookieValue(header, 'session').length > 0 ||
      parseCookieValue(header, 'role_token').length > 0;
  }

  private static apiHeaders(): Record<string, string> {
    return {
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'User-Agent': MOBILE_UA,
      'sec-ch-ua-platform': '"Android"',
      'x-requested-with': 'XMLHttpRequest'
    };
  }

  static async fetchCoursesPage(page: number, pageSize: number): Promise<OnlineCoursePage> {
    const conditions: CourseConditions = {
      keyword: '',
      classify_type: 'recently_started',
      display_studio_list: false
    };
    const payload: CourseListRequest = {
      fields: COURSE_FIELDS,
      page: page,
      page_size: pageSize,
      conditions: conditions,
      showScorePassedStatus: false
    };
    const body = JSON.stringify(payload);
    const opts = new HttpOptions();
    opts.method = http.RequestMethod.POST;
    opts.body = body;
    opts.headers = CourseOnlineService.apiHeaders();
    opts.headers['Content-Type'] = 'application/json';
    const res: HttpResult = await HttpClient.request(`${BASE}/api/my-courses`, opts);
    if (isAuthHtml(res.status, res.body)) {
      throw new CourseOnlineAuthError('畅课会话已失效，请重试。');
    }
    if (res.status !== 200) {
      throw new Error(`课程列表请求失败（HTTP ${res.status}）`);
    }
    return CourseOnlineService.parseCoursesPage(res.body);
  }

  private static parseCoursesPage(body: string): OnlineCoursePage {
    let decoded: Object;
    try {
      decoded = JSON.parse(body) as Object;
    } catch (e) {
      throw new Error('课程列表返回格式异常');
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      throw new Error('课程列表返回格式异常');
    }
    const root = decoded as Record<string, Object>;
    const courses: OnlineCourse[] = [];
    const rawCourses = root['courses'];
    if (Array.isArray(rawCourses)) {
      for (const raw of rawCourses as Object[]) {
        const course = CourseOnlineService.parseCourse(raw);
        if (course.id.length > 0) {
          courses.push(course);
        }
      }
    }
    const pages = Math.max(1, intValue(root['pages']));
    return { courses: courses, pages: pages };
  }

  private static parseCourse(raw: Object): OnlineCourse {
    const empty: Record<string, Object> = {};
    const map: Record<string, Object> = (raw !== null && typeof raw === 'object' && !Array.isArray(raw))
      ? raw as Record<string, Object> : empty;
    const display = str(map['display_name']);
    const plain = str(map['name']);
    const name = display.length > 0 ? display : plain;
    const names: string[] = [];
    const rawInstructors = map['instructors'];
    if (Array.isArray(rawInstructors)) {
      for (const item of rawInstructors as Object[]) {
        if (item !== null && typeof item === 'object' && !Array.isArray(item)) {
          const nameValue = str((item as Record<string, Object>)['name']);
          if (nameValue.length > 0) {
            names.push(nameValue);
          }
        }
      }
    }
    return {
      id: str(map['id']),
      name: name,
      chineseName: stripCourseEnglishName(name),
      courseCode: str(map['course_code']),
      instructorNames: names,
      startDate: str(map['start_date'])
    };
  }

  static sortCourses(input: OnlineCourse[]): OnlineCourse[] {
    const sorted: OnlineCourse[] = input.slice();
    sorted.sort((a: OnlineCourse, b: OnlineCourse) => {
      const sa = a.startDate;
      const sb = b.startDate;
      if (sa.length === 0 && sb.length === 0) {
        return 0;
      }
      if (sa.length === 0) {
        return 1;
      }
      if (sb.length === 0) {
        return -1;
      }
      if (sb > sa) {
        return 1;
      }
      if (sb < sa) {
        return -1;
      }
      return a.chineseName > b.chineseName ? 1 : (a.chineseName < b.chineseName ? -1 : 0);
    });
    return sorted;
  }

  static async fetchCoursewareFiles(courseId: string): Promise<CoursewareFile[]> {
    if (courseId.length === 0) {
      throw new Error('课程缺少 ID');
    }
    const url = `${BASE}/api/courses/${encodeURIComponent(courseId)}/activities?sub_course_id=0`;
    const res: HttpResult = await HttpClient.get(url, CourseOnlineService.apiHeaders());
    if (isAuthHtml(res.status, res.body)) {
      throw new CourseOnlineAuthError('畅课会话已失效，请重试。');
    }
    if (res.status !== 200) {
      throw new Error(`课件列表请求失败（HTTP ${res.status}）`);
    }
    return CourseOnlineService.parseCoursewareFiles(courseId, res.body);
  }

  private static parseCoursewareFiles(courseId: string, body: string): CoursewareFile[] {
    let decoded: Object;
    try {
      decoded = JSON.parse(body) as Object;
    } catch (e) {
      throw new Error('课件活动返回格式异常');
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      throw new Error('课件活动返回格式异常');
    }
    const root = decoded as Record<string, Object>;
    const rawActivities = root['activities'];
    if (!Array.isArray(rawActivities)) {
      throw new Error('课件活动返回格式异常');
    }
    const files: CoursewareFile[] = [];
    const seen: Set<string> = new Set<string>();
    for (const rawActivity of rawActivities as Object[]) {
      if (rawActivity === null || typeof rawActivity !== 'object' || Array.isArray(rawActivity)) {
        throw new Error('课件活动返回格式异常');
      }
      const activity = rawActivity as Record<string, Object>;
      if (str(activity['type']) !== 'material') {
        continue;
      }
      const activityId = str(activity['id']);
      if (activityId.length === 0) {
        throw new Error('课件活动返回格式异常');
      }
      const activityTitle = str(activity['title']);
      const rawUploads = activity['uploads'];
      if (rawUploads === undefined || rawUploads === null) {
        continue;
      }
      if (!Array.isArray(rawUploads)) {
        throw new Error('课件活动返回格式异常');
      }
      for (const rawUpload of rawUploads as Object[]) {
        if (rawUpload === null || typeof rawUpload !== 'object' || Array.isArray(rawUpload)) {
          throw new Error('课件活动返回格式异常');
        }
        const upload = rawUpload as Record<string, Object>;
        const fileId = str(upload['reference_id']);
        const uploadId = str(upload['id']);
        const name = str(upload['name']);
        const size = intValue(upload['size']);
        const type = str(upload['type']);
        if (fileId.length === 0) {
          continue;
        }
        const key = `${courseId}:${activityId}:${fileId}`;
        if (!seen.has(key)) {
          seen.add(key);
          files.push({
            activityId: activityId,
            activityTitle: activityTitle,
            courseId: courseId,
            fileId: fileId,
            uploadId: uploadId,
            name: name.length > 0 ? name : 'courseware',
            size: size,
            type: type,
            sizeLabel: formatFileSize(size)
          });
        }
      }
    }
    files.sort((a: CoursewareFile, b: CoursewareFile) => {
      if (a.activityTitle > b.activityTitle) {
        return 1;
      }
      if (a.activityTitle < b.activityTitle) {
        return -1;
      }
      return a.name > b.name ? 1 : (a.name < b.name ? -1 : 0);
    });
    return files;
  }

  static localDir(context: common.UIAbilityContext, courseId: string): string {
    return `${context.filesDir}/courseware/${sanitizeFileName(courseId)}`;
  }

  static localPath(context: common.UIAbilityContext, courseId: string, file: CoursewareFile): string {
    return `${CourseOnlineService.localDir(context, courseId)}/${sanitizeFileName(file.name)}`;
  }

  static ensureDir(dir: string): void {
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      }
    } catch (e) {
      fileIo.mkdirSync(dir, true);
    }
  }

  static fileExists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (e) {
      return false;
    }
  }

  private static removeIfExists(path: string): void {
    try {
      if (CourseOnlineService.fileExists(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (e) {
      hilog.info(0x0000, TAG, 'online remove err %{public}s', JSON.stringify(e));
    }
  }

  private static downloadHeaders(): Record<string, string> {
    const headers: Record<string, string> = {
      'User-Agent': MOBILE_UA,
      'Accept': '*/*',
      'x-requested-with': 'XMLHttpRequest'
    };
    const cookie = HttpClient.cookieHeader(BASE);
    if (cookie.length > 0) {
      headers['Cookie'] = cookie;
    }
    return headers;
  }

  private static blobUrl(file: CoursewareFile): string {
    return `${BASE}/api/uploads/${encodeURIComponent(file.uploadId)}/blob?preview=true` +
      `&refer_type=learning_activity&refer_id=${encodeURIComponent(file.activityId)}`;
  }

  private static async resolveReferenceUrl(file: CoursewareFile): Promise<string> {
    const api = `${BASE}/api/uploads/reference/document/${encodeURIComponent(file.fileId)}/url?preview=true`;
    const res: HttpResult = await HttpClient.get(api, CourseOnlineService.apiHeaders());
    if (isAuthHtml(res.status, res.body)) {
      throw new CourseOnlineAuthError('畅课会话已失效，请重试。');
    }
    if (res.status !== 200) {
      throw new Error(`获取下载链接失败（HTTP ${res.status}）`);
    }
    let decoded: Object;
    try {
      decoded = JSON.parse(res.body) as Object;
    } catch (e) {
      throw new Error('下载链接返回格式异常');
    }
    const root = decoded as Record<string, Object>;
    const status = str(root['status']);
    const rawUrl = str(root['url']);
    if (status === 'failed' || rawUrl.length === 0) {
      throw new Error('无法获取下载链接');
    }
    return HttpClient.resolveUrl(BASE, rawUrl);
  }

  private static runDownloadTask(context: common.UIAbilityContext, url: string,
    destPath: string, onProgress: (received: number, total: number) => void): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      let settled = false;
      const finish = (error: boolean, message: string) => {
        if (settled) {
          return;
        }
        settled = true;
        if (error) {
          reject(new Error(message));
        } else {
          resolve();
        }
      };
      request.downloadFile(context, {
        url: url,
        header: CourseOnlineService.downloadHeaders(),
        filePath: destPath,
        enableMetered: true,
        enableRoaming: true,
        background: false,
        title: 'MyCHU课件'
      }).then((task: request.DownloadTask) => {
        task.on('progress', (received: number, total: number) => {
          onProgress(received, total);
        });
        task.on('complete', () => {
          finish(false, '');
        });
        task.on('fail', (err: number) => {
          finish(true, `下载失败（${err}）`);
        });
      }).catch((err: Object) => {
        const msg = err instanceof Error ? err.message : JSON.stringify(err);
        finish(true, msg.length > 0 ? msg : '下载任务启动失败');
      });
    });
  }

  /** 下载课件：优先原件 blob，失败时回退到文档预览链接；按课程保存到应用 filesDir/courseware/<courseId>。 */
  static async downloadCourseware(context: common.UIAbilityContext, courseId: string, file: CoursewareFile,
    onProgress: (received: number, total: number) => void): Promise<DownloadedCourseware> {
    const dir = CourseOnlineService.localDir(context, courseId);
    CourseOnlineService.ensureDir(dir);
    const dest = CourseOnlineService.localPath(context, courseId, file);
    CourseOnlineService.removeIfExists(dest);
    if (file.uploadId.length > 0) {
      try {
        await CourseOnlineService.runDownloadTask(context, CourseOnlineService.blobUrl(file), dest, onProgress);
        if (CourseOnlineService.fileExists(dest)) {
          return { fileId: file.fileId, name: file.name, path: dest };
        }
      } catch (e) {
        hilog.info(0x0000, TAG, 'online blob download failed, fallback: %{public}s',
          e instanceof Error ? e.message : JSON.stringify(e));
      }
      CourseOnlineService.removeIfExists(dest);
    }
    const fallback = await CourseOnlineService.resolveReferenceUrl(file);
    await CourseOnlineService.runDownloadTask(context, fallback, dest, onProgress);
    if (!CourseOnlineService.fileExists(dest)) {
      throw new Error('文件保存失败');
    }
    return { fileId: file.fileId, name: file.name, path: dest };
  }
}