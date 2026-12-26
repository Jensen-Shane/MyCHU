import { http } from '@kit.NetworkKit';
import { url } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HttpClient, HttpOptions, HttpResult } from '../common/HttpClient';
import { Prefs } from '../common/Prefs';

const TAG: string = 'MyCHU';
const SESSION_KEY: string = 'chaoxing_session_v1';
const MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36';

export const CHAOXING_LOGIN_URL: string =
  'https://passport2.chaoxing.com/login?newversion=true&refer=https%3A%2F%2Fi.chaoxing.com%2F';
const COURSES_API: string = 'https://mooc1-api.chaoxing.com/mycourse/backclazzdata';
const ASSIGNMENTS_API: string = 'https://mooc1-api.chaoxing.com/mooc-ans/work/stu-work';
const EXAMS_API: string = 'https://mooc1-api.chaoxing.com/exam-ans/exam/phone/examcode';
const NOTICES_API: string = 'https://notice.chaoxing.com/pc/notice/getNoticeList';
const PROFILE_URL: string = 'https://i.chaoxing.com/base';

const SHARED_AUTH_NAMES: string[] = [
  '_uid', 'UID', 'vc3', 'uf', '_d', 'fid', 'DSSTASH_LOG', 'xxtenc', 'lv', 'sso_puid', 'source',
  'cx_p_token', 'p_auth_token'
];

export enum ChaoxingSection {
  Courses = 'courses',
  Assignments = 'assignments',
  Exams = 'exams',
  Notices = 'notices'
}

export enum ChaoxingTaskStatus {
  Pending = 'pending',
  Submitted = 'submitted',
  Graded = 'graded',
  Returned = 'returned',
  NotOpen = 'notOpen',
  Closed = 'closed',
  Unknown = 'unknown'
}

export enum ChaoxingFailure {
  NotSignedIn = 'not_signed_in',
  Authentication = 'authentication',
  Verification = 'verification',
  Unavailable = 'unavailable',
  InvalidResponse = 'invalid_response'
}

export class ChaoxingException extends Error {
  kind: ChaoxingFailure;

  constructor(kind: ChaoxingFailure, message?: string) {
    super(message !== undefined && message.length > 0 ? message : ChaoxingException.messageOf(kind));
    this.name = 'ChaoxingException';
    this.kind = kind;
  }

  static messageOf(kind: ChaoxingFailure): string {
    switch (kind) {
      case ChaoxingFailure.NotSignedIn:
        return '请先登录学习通账号。';
      case ChaoxingFailure.Authentication:
        return '学习通登录已失效，请重新登录。';
      case ChaoxingFailure.Verification:
        return '学习通需要安全验证，请打开官方页面完成验证后重试。';
      case ChaoxingFailure.Unavailable:
        return '学习通暂时无法连接，请稍后重试。';
      case ChaoxingFailure.InvalidResponse:
        return '学习通返回了无法识别的数据，请打开官方页面查看。';
      default:
        return '学习通操作失败，请重试。';
    }
  }
}

export interface ChaoxingItem {
  id: string;
  title: string;
  courseName: string;
  status: ChaoxingTaskStatus;
  statusText: string;
  at: number;
  estimated: boolean;
  unread: boolean;
  url: string;
  canonicalUrl: string;
}

export interface ChaoxingPageData {
  items: ChaoxingItem[];
  cursor: string;
  fetchedAt: number;
}

export interface ChaoxingAttachment {
  name: string;
  url: string;
}

export interface ChaoxingNoticeDetail {
  text: string;
  attachments: ChaoxingAttachment[];
}

export interface ChaoxingSessionInfo {
  uid: string;
  displayName: string;
}

interface ChaoxingCookieRecord {
  name: string;
  value: string;
  domain: string;
  path: string;
  hostOnly: boolean;
}

interface ChaoxingStoredSession {
  uid: string;
  displayName: string;
  cookies: ChaoxingCookieRecord[];
  savedAt: number;
}

function emptyPage(): ChaoxingPageData {
  return { items: [], cursor: '', fetchedAt: Date.now() };
}

function decodeEntities(value: string): string {
  return value.replace(/&nbsp;/gi, ' ').replace(/&amp;/gi, '&').replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>').replace(/&quot;/gi, '"').replace(/&#39;/g, '\'')
    .replace(/&#x27;/gi, '\'');
}

function stripHtml(value: string): string {
  let s = value.replace(/<script\b[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style\b[\s\S]*?<\/style>/gi, ' ');
  s = s.replace(/<br\s*\/?>/gi, '\n');
  s = s.replace(/<\/(p|div|li|tr|h[1-6])>/gi, '\n');
  s = s.replace(/<[^>]+>/g, '');
  s = decodeEntities(s);
  s = s.replace(/\r/g, '').replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n');
  return s.trim();
}

function compactText(value: string): string {
  return decodeEntities(value.replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
}

function extractAttr(attrText: string, name: string): string {
  const re = new RegExp(`${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`, 'i');
  const m = re.exec(attrText);
  if (m === null) {
    return '';
  }
  return decodeEntities(m[1] !== undefined ? m[1] : (m[2] !== undefined ? m[2] : (m[3] !== undefined ? m[3] : '')));
}

function firstTagInner(inner: string, tagName: string): string {
  const re = new RegExp(`<${tagName}\\b[^>]*>([\\s\\S]*?)<\\/${tagName}>`, 'i');
  const m = re.exec(inner);
  return m !== null ? m[1] : '';
}

function classText(inner: string, className: string): string {
  const re = new RegExp(`<[a-zA-Z0-9]+\\b[^>]*class\\s*=\\s*["'][^"']*${className}[^"']*["'][^>]*>([\\s\\S]*?)<\\/[a-zA-Z0-9]+>`, 'i');
  const m = re.exec(inner);
  return m !== null ? compactText(m[1]) : '';
}

function parseDigits(value: Object | undefined | null): string {
  if (value === undefined || value === null) {
    return '';
  }
  const text = typeof value === 'string' || typeof value === 'number' ? value.toString().trim() : '';
  return /^[0-9]+$/.test(text) ? text : '';
}

function textValue(value: Object | undefined | null): string {
  if (value === undefined || value === null) {
    return '';
  }
  return typeof value === 'string' ? (value as string).trim() : value.toString().trim();
}

function isRecord(value: Object | undefined | null): boolean {
  return value !== undefined && value !== null && typeof value === 'object' && !Array.isArray(value);
}

function firstPresent(obj: Record<string, Object>, keys: string[]): Object | undefined {
  for (const key of keys) {
    const value = obj[key];
    if (value !== undefined && value !== null) {
      return value;
    }
  }
  return undefined;
}

function timestampMs(raw: string): number {
  const value = raw.trim();
  if (value.length === 0) {
    return 0;
  }
  if (/^[0-9]+$/.test(value)) {
    const n = Number.parseInt(value, 10);
    if (Number.isFinite(n) && n > 1000000000) {
      return n < 100000000000 ? n * 1000 : n;
    }
    return 0;
  }
  const m = /(20\d{2})[-/](\d{1,2})[-/](\d{1,2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?(Z|[+-]\d{2}:\d{2})?/.exec(value);
  if (m === null) {
    return 0;
  }
  const year = Number.parseInt(m[1], 10);
  const month = Number.parseInt(m[2], 10);
  const day = Number.parseInt(m[3], 10);
  const hour = Number.parseInt(m[4], 10);
  const minute = Number.parseInt(m[5], 10);
  const second = m[6] !== undefined ? Number.parseInt(m[6], 10) : 0;
  if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 || second > 59) {
    return 0;
  }
  let ms = Date.UTC(year, month - 1, day, hour, minute, second);
  const tz = m[7];
  if (tz === undefined) {
    ms -= 8 * 3600 * 1000;
  } else if (tz !== 'Z') {
    const sign = tz.startsWith('-') ? -1 : 1;
    const tzHour = Number.parseInt(tz.substring(1, 3), 10);
    const tzMin = Number.parseInt(tz.substring(4, 6), 10);
    ms -= sign * (tzHour * 60 + tzMin) * 60 * 1000;
  }
  return ms;
}

function remainingMs(text: string, now: number): number {
  const m = /剩余\s*((?:\d+\s*(?:天|小时|分钟)\s*)+)/.exec(text);
  if (m === null) {
    return 0;
  }
  let total = 0;
  const partRe = /(\d+)\s*(天|小时|分钟)/g;
  let part: RegExpExecArray | null = partRe.exec(m[1]);
  while (part !== null) {
    const n = Number.parseInt(part[1], 10);
    if (part[2] === '天') {
      total += n * 86400000;
    } else if (part[2] === '小时') {
      total += n * 3600000;
    } else {
      total += n * 60000;
    }
    part = partRe.exec(m[1]);
  }
  return total > 0 ? now + total : 0;
}

function taskStatusOf(stateText: string, notOpen: boolean): ChaoxingTaskStatus {
  if (notOpen || stateText.indexOf('未开始') >= 0 || stateText.indexOf('未开放') >= 0) {
    return ChaoxingTaskStatus.NotOpen;
  }
  if (stateText.indexOf('退回') >= 0 || stateText.indexOf('打回') >= 0) {
    return ChaoxingTaskStatus.Returned;
  }
  if (stateText.indexOf('未提交') >= 0 || stateText.indexOf('未交') >= 0 || stateText.indexOf('进行中') >= 0) {
    return ChaoxingTaskStatus.Pending;
  }
  if (stateText.indexOf('已批阅') >= 0 || stateText.indexOf('已完成') >= 0) {
    return ChaoxingTaskStatus.Graded;
  }
  if (stateText.indexOf('已提交') >= 0 || stateText.indexOf('待批阅') >= 0) {
    return ChaoxingTaskStatus.Submitted;
  }
  if (stateText.indexOf('已截止') >= 0 || stateText.indexOf('已结束') >= 0) {
    return ChaoxingTaskStatus.Closed;
  }
  return ChaoxingTaskStatus.Unknown;
}

export function needsChaoxingAction(status: ChaoxingTaskStatus): boolean {
  return status === ChaoxingTaskStatus.Pending || status === ChaoxingTaskStatus.Returned;
}

/** 按东八区墙钟格式化毫秒时间戳。 */
export function formatChaoxingTime(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  const d = new Date(ms + 8 * 3600 * 1000);
  const two = (n: number): string => n < 10 ? `0${n}` : `${n}`;
  return `${two(d.getUTCMonth() + 1)}-${two(d.getUTCDate())} ${two(d.getUTCHours())}:${two(d.getUTCMinutes())}`;
}

function checkResponse(status: number, body: string): void {
  const lower = body.toLowerCase();
  if (status === 202 || lower.indexOf('antispider') >= 0 || lower.indexOf('访问验证') >= 0 ||
    lower.indexOf('安全验证') >= 0) {
    throw new ChaoxingException(ChaoxingFailure.Verification);
  }
  if (status === 401 || status === 403 || lower.indexOf('passport2.chaoxing.com/login') >= 0 ||
    lower.indexOf('id="loginform"') >= 0 ||
    (lower.indexOf('id="phone"') >= 0 && lower.indexOf('id="pwd"') >= 0)) {
    throw new ChaoxingException(ChaoxingFailure.Authentication);
  }
  if (status !== 200) {
    throw new ChaoxingException(ChaoxingFailure.Unavailable);
  }
}

function parseJsonObject(body: string): Record<string, Object> {
  let decoded: Object;
  try {
    decoded = JSON.parse(body) as Object;
  } catch (e) {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  if (!isRecord(decoded)) {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  return decoded as Record<string, Object>;
}

function parseCourses(body: string): ChaoxingItem[] {
  checkResponse(200, body);
  const data = parseJsonObject(body);
  const result = data['result'];
  if (result !== 1 && result !== true) {
    throw new ChaoxingException(ChaoxingFailure.Authentication);
  }
  const rawRows = data['channelList'];
  if (rawRows === undefined || rawRows === null || !Array.isArray(rawRows)) {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  const seen: Map<string, ChaoxingItem> = new Map<string, ChaoxingItem>();
  for (const rawRow of rawRows as Object[]) {
    if (!isRecord(rawRow)) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const row = rawRow as Record<string, Object>;
    const content = row['content'];
    if (!isRecord(content)) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const contentObj = content as Record<string, Object>;
    const container = contentObj['course'];
    if (container === undefined || container === null) {
      continue;
    }
    let rawCourse: Object | undefined | null = container;
    if (isRecord(container)) {
      rawCourse = (container as Record<string, Object>)['data'];
    } else if (Array.isArray(container)) {
      const arr = container as Object[];
      if (arr.length === 0) {
        continue;
      }
      rawCourse = arr[0];
    }
    if (Array.isArray(rawCourse)) {
      const arr2 = rawCourse as Object[];
      if (arr2.length === 0) {
        continue;
      }
      rawCourse = arr2[0];
    }
    if (!isRecord(rawCourse)) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const course = rawCourse as Record<string, Object>;
    const courseId = parseDigits(course['id']);
    const classSource = contentObj['id'] !== undefined && contentObj['id'] !== null ? contentObj['id'] :
      (contentObj['clazzId'] !== undefined && contentObj['clazzId'] !== null ? contentObj['clazzId'] : row['key']);
    const classId = parseDigits(classSource);
    const title = textValue(course['name']);
    if (courseId.length === 0 || classId.length === 0 || title.length === 0) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const cpiRaw = contentObj['cpi'];
    const cpi = cpiRaw !== undefined && cpiRaw !== null ? parseDigits(cpiRaw) : '';
    let courseUrl = `https://mooc1.chaoxing.com/mycourse/studentcourse?courseId=${courseId}&clazzid=${classId}`;
    if (cpi.length > 0) {
      courseUrl += `&cpi=${cpi}`;
    }
    const key = `${courseId}:${classId}`;
    if (seen.has(key)) {
      continue;
    }
    const item: ChaoxingItem = {
      id: key,
      title: title,
      courseName: textValue(course['teacherfactor']),
      status: ChaoxingTaskStatus.Unknown,
      statusText: '',
      at: 0,
      estimated: false,
      unread: false,
      url: courseUrl,
      canonicalUrl: courseUrl
    };
    seen.set(key, item);
  }
  const items: ChaoxingItem[] = [];
  seen.forEach((v: ChaoxingItem) => {
    items.push(v);
  });
  return items;
}

function resolveChaoxingHttps(raw: string, base: string): string {
  try {
    const resolved = new url.URL(raw, base);
    const host = resolved.hostname.toLowerCase();
    if (resolved.protocol !== 'https:' || (host !== 'chaoxing.com' && !host.endsWith('.chaoxing.com'))) {
      return '';
    }
    return resolved.toString();
  } catch (e) {
    return '';
  }
}

function parseTasks(body: string, exams: boolean, now: number): ChaoxingItem[] {
  checkResponse(200, body);
  const baseApi = exams ? EXAMS_API : ASSIGNMENTS_API;
  let ksListInner = '';
  if (exams) {
    const ulRe = /<ul\b[^>]*class\s*=\s*["'][^"']*ks_list[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
    let um: RegExpExecArray | null = ulRe.exec(body);
    while (um !== null) {
      ksListInner += `\n${um[1]}`;
      um = ulRe.exec(body);
    }
  }
  const liRe = /<li\b([^>]*)>([\s\S]*?)<\/li>/gi;
  const rows: string[] = [];
  const attrList: string[] = [];
  let m: RegExpExecArray | null = liRe.exec(body);
  while (m !== null) {
    const attrs = m[1];
    const inner = m[2];
    let matched = false;
    if (exams) {
      const dataAttr = extractAttr(attrs, 'data');
      matched = dataAttr.toLowerCase().indexOf('task-exam') >= 0 ||
        inner.toLowerCase().indexOf('ks_state') >= 0 ||
        extractAttr(attrs, 'data-starttime').length > 0 ||
        (ksListInner.length > 0 && ksListInner.indexOf(inner) >= 0);
    } else {
      const onclick = extractAttr(attrs, 'onclick').trim().toLowerCase();
      matched = onclick.startsWith('gotask');
    }
    if (matched) {
      attrList.push(attrs);
      rows.push(inner);
    }
    m = liRe.exec(body);
  }
  if (rows.length === 0) {
    const plain = compactText(body).replace(/\s+/g, '');
    const emptyWords: string[] = exams ? ['暂无考试', '没有考试', '无考试'] : ['暂无作业', '没有作业', '无作业'];
    for (const word of emptyWords) {
      if (plain.indexOf(word) >= 0) {
        return [];
      }
    }
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  const seen: Map<string, ChaoxingItem> = new Map<string, ChaoxingItem>();
  for (let i = 0; i < rows.length; i++) {
    const attrs = attrList[i];
    const inner = rows[i];
    let title = '';
    if (exams) {
      const attrTitle = extractAttr(attrs, 'title').trim();
      const dtInner = firstTagInner(inner, 'dt');
      title = attrTitle.length > 0 ? attrTitle : compactText(dtInner);
    } else {
      const pInner = firstTagInner(inner, 'p');
      title = compactText(pInner);
      if (title.length === 0) {
        title = extractAttr(attrs, 'title').trim();
      }
    }
    const rawUri = extractAttr(attrs, 'data').trim();
    if (title.length === 0 || rawUri.length === 0) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const resolvedStr = resolveChaoxingHttps(rawUri, baseApi);
    if (resolvedStr.length === 0) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    let resolved: url.URL;
    try {
      resolved = new url.URL(resolvedStr);
    } catch (e) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const param = (names: string[]): string => {
      for (const n of names) {
        const v = resolved.searchParams.get(n);
        if (v !== null && v.length > 0) {
          return v;
        }
      }
      return '';
    };
    const taskId = parseDigits(param(['taskrefId', 'examId', 'workId']));
    const courseId = parseDigits(param(['courseId', 'courseid']));
    const classId = parseDigits(param(['clazzId', 'classId', 'clazzid']));
    if (taskId.length === 0) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const rowText = compactText(inner);
    const courseMatch = /《([^》]+)》/.exec(rowText);
    const courseName = courseMatch !== null ? courseMatch[1].trim() : '';
    const state = classText(inner, exams ? 'ks_state' : 'status');
    const notOpen = exams && extractAttr(attrs, 'data-stopexam') === '1';
    const status = taskStatusOf(state, notOpen);
    const explicitRaw = extractAttr(attrs, exams ? 'data-starttime' : 'data-endtime');
    let at = timestampMs(explicitRaw);
    if (at === 0) {
      const label = exams ? '(?:考试时间|开始时间|领取时间)[：:]?\\s*' : '(?:截止时间|结束时间)[：:]?\\s*';
      const re = new RegExp(`${label}(20\\d{2}[-/]\\d{1,2}[-/]\\d{1,2}[ T]\\d{1,2}:\\d{2}(?::\\d{2})?)`);
      const tm = re.exec(rowText);
      if (tm !== null) {
        at = timestampMs(tm[1]);
      }
    }
    let estimated = false;
    if (at === 0 && !exams) {
      const est = remainingMs(rowText, now);
      if (est > 0) {
        at = est;
        estimated = true;
      }
    }
    let canonicalUrl = exams ? 'https://mooc1-api.chaoxing.com/exam-ans/exam/phone/task-exam' :
      'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/task-work';
    canonicalUrl += `?taskrefId=${encodeURIComponent(taskId)}`;
    if (courseId.length > 0) {
      canonicalUrl += `&courseId=${encodeURIComponent(courseId)}`;
    }
    if (classId.length > 0) {
      canonicalUrl += `&classId=${encodeURIComponent(classId)}`;
    }
    canonicalUrl += '&ut=s';
    const key = `${courseId}:${classId}:${taskId}`;
    const item: ChaoxingItem = {
      id: key,
      title: title,
      courseName: courseName,
      status: status,
      statusText: state,
      at: at,
      estimated: estimated,
      unread: false,
      url: resolvedStr,
      canonicalUrl: canonicalUrl
    };
    seen.set(key, item);
  }
  const items: ChaoxingItem[] = [];
  seen.forEach((v: ChaoxingItem) => {
    items.push(v);
  });
  return items;
}

function noticeTitleOf(row: Record<string, Object>): string {
  const direct = textValue(row['title']);
  if (direct.length > 0) {
    return direct;
  }
  const attachment = row['attachment'];
  if (attachment !== undefined && attachment !== null) {
    try {
      const decoded = typeof attachment === 'string' ? JSON.parse(attachment as string) as Object : attachment;
      if (Array.isArray(decoded)) {
        for (const entry of decoded as Object[]) {
          if (!isRecord(entry)) {
            continue;
          }
          const values = Object.values(entry as Record<string, Object>);
          for (const val of values) {
            if (isRecord(val)) {
              const t = textValue((val as Record<string, Object>)['title']);
              if (t.length > 0) {
                return t;
              }
            }
          }
        }
      }
    } catch (e) {
      // 附件摘要不可用时用正文兜底。
    }
  }
  const content = textValue(row['content']).split(/[\r\n]/)[0].trim();
  if (content.length === 0) {
    return '无标题通知';
  }
  return content.length > 100 ? content.substring(0, 100) : content;
}

function parseNotices(body: string, now: number, previousCursor: string): ChaoxingPageData {
  const data = parseJsonObject(body);
  const notices = data['notices'];
  if (!isRecord(notices)) {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  const noticesObj = notices as Record<string, Object>;
  const list = noticesObj['list'];
  if (list === undefined || list === null || !Array.isArray(list)) {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  const items: ChaoxingItem[] = [];
  const seen: Map<string, ChaoxingItem> = new Map<string, ChaoxingItem>();
  for (const rawRow of list as Object[]) {
    if (!isRecord(rawRow)) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const row = rawRow as Record<string, Object>;
    const rawId = firstPresent(row, ['uuid', 'id']);
    const id = textValue(rawId);
    if (!/^[A-Za-z0-9_$-]+$/.test(id)) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const title = noticeTitleOf(row);
    if (title.length === 0) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const senderRaw = firstPresent(row, ['createrName', 'sendPersonName', 'senderName']);
    const timeRaw = firstPresent(row, ['sendTime', 'insertTime']);
    const readRaw = firstPresent(row, ['isread', 'isRead']);
    const readText = textValue(readRaw);
    const noticeUrl = 'https://notice.chaoxing.com/pc/notice/myNotice';
    const item: ChaoxingItem = {
      id: id,
      title: title,
      courseName: textValue(senderRaw),
      status: ChaoxingTaskStatus.Unknown,
      statusText: '',
      at: timestampMs(timeRaw !== undefined ? textValue(timeRaw) : ''),
      estimated: false,
      unread: readText === '0' || readText.toLowerCase() === 'false',
      url: noticeUrl,
      canonicalUrl: noticeUrl
    };
    seen.set(id, item);
  }
  seen.forEach((v: ChaoxingItem) => {
    items.push(v);
  });
  const rawCursor = textValue(noticesObj['lastGetId']);
  const cursor = items.length === 0 || rawCursor.length === 0 || rawCursor === previousCursor ? '' : rawCursor;
  return { items: items, cursor: cursor, fetchedAt: now };
}

function parseNoticeDetail(body: string): ChaoxingNoticeDetail {
  checkResponse(200, body);
  const data = parseJsonObject(body);
  if (data['status'] !== true || !isRecord(data['msg'])) {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  const msg = data['msg'] as Record<string, Object>;
  const content = msg['content'];
  if (typeof content !== 'string') {
    throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
  }
  const attachments: ChaoxingAttachment[] = [];
  const rawAttachment = msg['attachment'];
  if (rawAttachment !== undefined && rawAttachment !== null) {
    let parsed: Object | null = null;
    if (typeof rawAttachment === 'string') {
      const text = (rawAttachment as string).trim();
      if (text.length > 0) {
        try {
          parsed = JSON.parse(text) as Object;
        } catch (e) {
          parsed = null;
        }
      }
    } else {
      parsed = rawAttachment;
    }
    if (parsed !== null && Array.isArray(parsed)) {
      const extractOne = (map: Record<string, Object>): ChaoxingAttachment | null => {
        const rawUrl = firstPresent(map, ['url', 'downloadUrl', 'attUrl']);
        const urlText = textValue(rawUrl);
        if (urlText.length === 0) {
          return null;
        }
        const resolved = resolveChaoxingHttps(urlText, 'https://notice.chaoxing.com/');
        if (resolved.length === 0) {
          return null;
        }
        const rawName = firstPresent(map, ['name', 'title', 'fileName']);
        const name = textValue(rawName);
        return { name: name.length > 0 ? name : '附件', url: resolved };
      };
      for (const entry of parsed as Object[]) {
        if (!isRecord(entry)) {
          continue;
        }
        const entryObj = entry as Record<string, Object>;
        const direct = extractOne(entryObj);
        if (direct !== null) {
          attachments.push(direct);
          continue;
        }
        for (const key of Object.keys(entryObj)) {
          const nested = entryObj[key];
          if (isRecord(nested)) {
            const candidate = extractOne(nested as Record<string, Object>);
            if (candidate !== null) {
              attachments.push(candidate);
            }
          }
        }
      }
    }
  }
  return { text: stripHtml(content as string), attachments: attachments };
}

function isSharedAuthName(name: string): boolean {
  return SHARED_AUTH_NAMES.indexOf(name) >= 0;
}

function parseCookiePairs(header: string): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (const raw of header.split(';')) {
    const pair = raw.trim();
    const eq = pair.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const name = pair.substring(0, eq).trim();
    const value = pair.substring(eq + 1).trim();
    if (name.length > 0 && value.length > 0 && !name.startsWith('#') && name.indexOf('\t') < 0) {
      map.set(name, value);
    }
  }
  return map;
}

function mergeHeaderIntoCookies(cookies: ChaoxingCookieRecord[], host: string,
  header: string): ChaoxingCookieRecord[] {
  const incoming = parseCookiePairs(header);
  const result: ChaoxingCookieRecord[] = [];
  const seen: Map<string, boolean> = new Map<string, boolean>();
  for (const c of cookies) {
    if (incoming.has(c.name) && (c.domain === host || c.domain === 'chaoxing.com')) {
      continue;
    }
    result.push(c);
    seen.set(`${c.name}|${c.domain}`, true);
  }
  incoming.forEach((value: string, name: string) => {
    const shared = isSharedAuthName(name);
    const domain = shared ? 'chaoxing.com' : host;
    const key = `${name}|${domain}`;
    if (seen.has(key)) {
      return;
    }
    result.push({ name: name, value: value, domain: domain, path: '/', hostOnly: !shared });
    seen.set(key, true);
  });
  return result;
}

function cookieHeaderFor(cookies: ChaoxingCookieRecord[], host: string): string {
  const map: Map<string, string> = new Map<string, string>();
  // 先放共享根域 Cookie，再让更具体的主机 Cookie 覆盖同名项。
  for (const c of cookies) {
    if (c.domain === 'chaoxing.com' && c.name.length > 0) {
      map.set(c.name, c.value);
    }
  }
  for (const c of cookies) {
    if (c.domain !== 'chaoxing.com' && (c.domain === host || host.endsWith('.' + c.domain))) {
      map.set(c.name, c.value);
    }
  }
  const parts: string[] = [];
  map.forEach((value: string, name: string) => {
    parts.push(`${name}=${value}`);
  });
  return parts.join('; ');
}

export class ChaoxingService {
  private static session: ChaoxingStoredSession | null = null;
  private static initialized: boolean = false;

  static initialize(): void {
    if (ChaoxingService.initialized) {
      return;
    }
    ChaoxingService.initialized = true;
    const raw = Prefs.getString(SESSION_KEY, '');
    if (raw.length === 0) {
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const uid = textValue(parsed['uid']);
      if (!/^\d+$/.test(uid)) {
        return;
      }
      const rawCookies = parsed['cookies'];
      if (rawCookies === undefined || rawCookies === null || !Array.isArray(rawCookies)) {
        return;
      }
      const cookies: ChaoxingCookieRecord[] = [];
      for (const entry of rawCookies as Object[]) {
        if (!isRecord(entry)) {
          continue;
        }
        const obj = entry as Record<string, Object>;
        const name = textValue(obj['name']);
        const value = textValue(obj['value']);
        const domain = textValue(obj['domain']).toLowerCase();
        if (name.length === 0 || value.length === 0 || domain.length === 0) {
          continue;
        }
        cookies.push({
          name: name,
          value: value,
          domain: domain,
          path: textValue(obj['path']).length > 0 ? textValue(obj['path']) : '/',
          hostOnly: obj['hostOnly'] === true
        });
      }
      if (cookies.length === 0) {
        return;
      }
      ChaoxingService.session = {
        uid: uid,
        displayName: textValue(parsed['displayName']),
        cookies: cookies,
        savedAt: textValue(parsed['savedAt']).length > 0 ? Number(parsed['savedAt']) : Date.now()
      };
    } catch (e) {
      ChaoxingService.session = null;
    }
  }

  static sessionInfo(): ChaoxingSessionInfo | null {
    ChaoxingService.initialize();
    const s = ChaoxingService.session;
    if (s === null) {
      return null;
    }
    return { uid: s.uid, displayName: s.displayName };
  }

  private static persist(s: ChaoxingStoredSession): void {
    const cookies: Record<string, Object>[] = [];
    for (const c of s.cookies) {
      cookies.push({
        'name': c.name,
        'value': c.value,
        'domain': c.domain,
        'path': c.path,
        'hostOnly': c.hostOnly
      });
    }
    const payload: Record<string, Object> = {
      'uid': s.uid,
      'displayName': s.displayName,
      'cookies': cookies,
      'savedAt': s.savedAt
    };
    Prefs.putString(SESSION_KEY, JSON.stringify(payload));
  }

  /** 从 WebView 全部 Cookie 中按原版规则归一化学习通会话 Cookie。 */
  static async harvestCookies(): Promise<ChaoxingCookieRecord[]> {
    const all = await webview.WebCookieManager.fetchAllCookies(false);
    const map: Map<string, ChaoxingCookieRecord> = new Map<string, ChaoxingCookieRecord>();
    for (const raw of all) {
      const name = raw.name.trim();
      const value = raw.value;
      if (name.length === 0 || value.length === 0) {
        continue;
      }
      const originalDomain = raw.domain.trim().toLowerCase();
      const normalized = originalDomain.startsWith('.') ? originalDomain.substring(1) : originalDomain;
      if (normalized !== 'chaoxing.com' && !normalized.endsWith('.chaoxing.com')) {
        continue;
      }
      const shared = isSharedAuthName(name);
      const domain = shared ? 'chaoxing.com' : normalized;
      const hostOnly = shared ? false : !originalDomain.startsWith('.');
      const path = shared ? '/' : (raw.path.trim().length > 0 ? raw.path.trim() : '/');
      const key = `${name}|${domain}|${hostOnly}|${path}`;
      map.set(key, { name: name, value: value, domain: domain, path: path, hostOnly: hostOnly });
    }
    const result: ChaoxingCookieRecord[] = [];
    map.forEach((v: ChaoxingCookieRecord) => {
      result.push(v);
    });
    return result;
  }

  static extractUid(cookies: ChaoxingCookieRecord[]): string {
    for (const wanted of ['_uid', 'UID']) {
      for (const c of cookies) {
        if (c.name === wanted && /^[0-9]+$/.test(c.value)) {
          return c.value;
        }
      }
    }
    return '';
  }

  private static async send(cookies: ChaoxingCookieRecord[], method: http.RequestMethod, target: string,
    body: string, contentType: string): Promise<HttpResult> {
    let host = '';
    try {
      host = new url.URL(target).hostname.toLowerCase();
    } catch (e) {
      throw new ChaoxingException(ChaoxingFailure.Unavailable);
    }
    const header = cookieHeaderFor(cookies, host);
    HttpClient.importCookieHeader(target, header);
    const opts = new HttpOptions();
    opts.method = method;
    opts.headers = {
      'User-Agent': MOBILE_UA,
      'X-Requested-With': 'XMLHttpRequest',
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9'
    };
    if (body.length > 0) {
      opts.headers['Content-Type'] = contentType;
      opts.body = body;
    }
    let res: HttpResult;
    try {
      res = await HttpClient.request(target, opts);
    } catch (e) {
      hilog.info(0x0000, TAG, 'chaoxing http err %{public}s', JSON.stringify(e));
      throw new ChaoxingException(ChaoxingFailure.Unavailable);
    }
    const updatedHeader = HttpClient.getCookieHeaderForHost(host);
    if (updatedHeader.length > 0) {
      const merged = mergeHeaderIntoCookies(cookies, host, updatedHeader);
      cookies.length = 0;
      for (const c of merged) {
        cookies.push(c);
      }
    }
    return res;
  }

  private static async sendWithSession(session: ChaoxingStoredSession, method: http.RequestMethod,
    target: string, body: string, contentType: string): Promise<HttpResult> {
    const res = await ChaoxingService.send(session.cookies, method, target, body, contentType);
    return res;
  }

  private static async profileName(cookies: ChaoxingCookieRecord[]): Promise<string> {
    try {
      const res = await ChaoxingService.send(cookies, http.RequestMethod.GET, PROFILE_URL, '', '');
      if (res.status !== 200) {
        return '';
      }
      const patterns: string[] = [
        '<p[^>]*class\\s*=\\s*["\'][^"\']*userName[^"\']*["\'][^>]*>([\\s\\S]*?)<\\/p>',
        '<[a-zA-Z0-9]+[^>]*class\\s*=\\s*["\'][^"\']*user_name[^"\']*["\'][^>]*>([\\s\\S]*?)<\\/[a-zA-Z0-9]+>',
        '<[a-zA-Z0-9]+[^>]*id\\s*=\\s*["\']userName["\'][^>]*>([\\s\\S]*?)<\\/[a-zA-Z0-9]+>',
        '<[a-zA-Z0-9]+[^>]*class\\s*=\\s*["\'][^"\']*personalName[^"\']*["\'][^>]*>([\\s\\S]*?)<\\/[a-zA-Z0-9]+>'
      ];
      for (const p of patterns) {
        const m = new RegExp(p, 'i').exec(res.body);
        if (m !== null) {
          const text = compactText(m[1]);
          if (text.length > 0) {
            return text;
          }
        }
      }
      const dataName = /data-name\s*=\s*"([^"]+)"/i.exec(res.body);
      if (dataName !== null) {
        return compactText(dataName[1]);
      }
    } catch (e) {
      // 昵称获取失败不影响登录。
    }
    return '';
  }

  /** 登录页回跳 i.chaoxing.com 后，验证 Cookie 有效并保存会话。 */
  static async verifyAndSignIn(cookies: ChaoxingCookieRecord[]): Promise<ChaoxingSessionInfo> {
    const uid = ChaoxingService.extractUid(cookies);
    if (uid.length === 0) {
      throw new ChaoxingException(ChaoxingFailure.Authentication);
    }
    const urlCourses = `${COURSES_API}?view=json&mcode=${encodeURIComponent(uid)}`;
    let res: HttpResult;
    try {
      res = await ChaoxingService.send(cookies, http.RequestMethod.GET, urlCourses, '', '');
    } catch (e) {
      throw new ChaoxingException(ChaoxingFailure.Unavailable);
    }
    checkResponse(res.status, res.body);
    parseCourses(res.body);
    const displayName = await ChaoxingService.profileName(cookies);
    const now = Date.now();
    const stored: ChaoxingStoredSession = {
      uid: uid,
      displayName: displayName,
      cookies: cookies,
      savedAt: now
    };
    ChaoxingService.session = stored;
    ChaoxingService.persist(stored);
    hilog.info(0x0000, TAG, 'chaoxing sign in ok uidLen=%{public}d cookies=%{public}d', uid.length, cookies.length);
    return { uid: uid, displayName: displayName };
  }

  static async loadSection(section: ChaoxingSection, cursor: string = ''): Promise<ChaoxingPageData> {
    ChaoxingService.initialize();
    const session = ChaoxingService.session;
    if (session === null) {
      throw new ChaoxingException(ChaoxingFailure.NotSignedIn);
    }
    const now = Date.now();
    let target = '';
    let method = http.RequestMethod.GET;
    let body = '';
    let contentType = '';
    if (section === ChaoxingSection.Courses) {
      target = `${COURSES_API}?view=json&mcode=${encodeURIComponent(session.uid)}`;
    } else if (section === ChaoxingSection.Assignments) {
      target = ASSIGNMENTS_API;
    } else if (section === ChaoxingSection.Exams) {
      target = EXAMS_API;
    } else {
      target = NOTICES_API;
      method = http.RequestMethod.POST;
      contentType = 'application/x-www-form-urlencoded; charset=utf-8';
      const year = new Date(now + 8 * 3600 * 1000).getUTCFullYear();
      const fields: string[][] = [
        ['type', '2'], ['notice_type', ''], ['lastValue', cursor], ['sort', ''], ['folderUUID', ''],
        ['kw', ''], ['startTime', ''], ['endTime', ''], ['gKw', ''], ['gName', ''], ['year', `${year}`],
        ['tag', ''], ['fidsCode', ''], ['queryFolderNoticePrevYear', '0'], ['filterSenderPuids', ''],
        ['filterTags', '']
      ];
      const parts: string[] = [];
      for (const pair of fields) {
        parts.push(`${pair[0]}=${encodeURIComponent(pair[1])}`);
      }
      body = parts.join('&');
    }
    const res = await ChaoxingService.sendWithSession(session, method, target, body, contentType);
    ChaoxingService.persist(session);
    checkResponse(res.status, res.body);
    if (section === ChaoxingSection.Courses) {
      return { items: parseCourses(res.body), cursor: '', fetchedAt: now };
    }
    if (section === ChaoxingSection.Assignments) {
      return { items: parseTasks(res.body, false, now), cursor: '', fetchedAt: now };
    }
    if (section === ChaoxingSection.Exams) {
      return { items: parseTasks(res.body, true, now), cursor: '', fetchedAt: now };
    }
    return parseNotices(res.body, now, cursor);
  }

  static async loadNoticeDetail(id: string): Promise<ChaoxingNoticeDetail> {
    ChaoxingService.initialize();
    const session = ChaoxingService.session;
    if (session === null) {
      throw new ChaoxingException(ChaoxingFailure.NotSignedIn);
    }
    if (!/^[A-Za-z0-9_$-]+$/.test(id)) {
      throw new ChaoxingException(ChaoxingFailure.InvalidResponse);
    }
    const target = `https://notice.chaoxing.com/pc/notice/${encodeURIComponent(id)}/getNoticeDetail?sendTag=0`;
    const res = await ChaoxingService.send(session.cookies, http.RequestMethod.GET, target, '', '');
    ChaoxingService.persist(session);
    return parseNoticeDetail(res.body);
  }

  /** 仅清理 WebView 中学习通域 Cookie，不影响其他站点。 */
  static async clearBrowserCookies(): Promise<void> {
    try {
      const all = await webview.WebCookieManager.fetchAllCookies(false);
      for (const raw of all) {
        const domain = raw.domain.trim().toLowerCase();
        const normalized = domain.startsWith('.') ? domain.substring(1) : domain;
        if (normalized !== 'chaoxing.com' && !normalized.endsWith('.chaoxing.com')) {
          continue;
        }
        if (raw.name.trim().length === 0) {
          continue;
        }
        try {
          const path = raw.path.trim().length > 0 ? raw.path.trim() : '/';
          const seedUrl = `https://${normalized}${path.startsWith('/') ? path : '/'}`;
          let value = `${raw.name}=; Path=${path}; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT`;
          if (domain.startsWith('.')) {
            value += `; Domain=.${normalized}`;
          }
          webview.WebCookieManager.configCookieSync(seedUrl, value);
        } catch (e) {
          // 忽略单个 Cookie 清理失败。
        }
      }
    } catch (e) {
      // 读取失败时不做处理。
    }
  }

  /** 将保存的学习通 Cookie 播种到 WebView（详情页/官方页面）。 */
  static seedWebCookies(): number {
    ChaoxingService.initialize();
    const session = ChaoxingService.session;
    if (session === null) {
      return 0;
    }
    let count = 0;
    for (const c of session.cookies) {
      try {
        const host = c.domain === 'chaoxing.com' ? 'i.chaoxing.com' : c.domain;
        const path = c.path.startsWith('/') ? c.path : '/';
        const seedUrl = `https://${host}${path}`;
        let value = `${c.name}=${c.value}; Path=${path}`;
        if (!c.hostOnly) {
          value += `; Domain=.${c.domain}`;
        }
        webview.WebCookieManager.configCookieSync(seedUrl, value);
        count++;
      } catch (e) {
        // 单个 Cookie 写入失败不影响其余 Cookie。
      }
    }
    return count;
  }

  static async logout(): Promise<void> {
    ChaoxingService.initialize();
    const session = ChaoxingService.session;
    if (session !== null) {
      for (const c of session.cookies) {
        try {
          const host = c.domain === 'chaoxing.com' ? 'i.chaoxing.com' : c.domain;
          const path = c.path.startsWith('/') ? c.path : '/';
          const seedUrl = `https://${host}${path}`;
          let value = `${c.name}=; Path=${path}; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT`;
          if (!c.hostOnly) {
            value += `; Domain=.${c.domain}`;
          }
          webview.WebCookieManager.configCookieSync(seedUrl, value);
        } catch (e) {
          // 忽略单个清理失败。
        }
      }
    }
    ChaoxingService.session = null;
    ChaoxingService.initialized = true;
    Prefs.remove(SESSION_KEY);
    hilog.info(0x0000, TAG, 'chaoxing signed out');
  }

  static empty(): ChaoxingPageData {
    return emptyPage();
  }

  private static cacheKey(section: ChaoxingSection): string {
    return `chaoxing_cache_${section}`;
  }

  static cachedSection(section: ChaoxingSection): ChaoxingPageData | null {
    const raw = Prefs.getString(ChaoxingService.cacheKey(section), '');
    if (raw.length === 0) {
      return null;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, Object>;
      const rawItems = obj['items'];
      if (rawItems === undefined || rawItems === null || !Array.isArray(rawItems)) {
        return null;
      }
      const items: ChaoxingItem[] = [];
      for (const entry of rawItems as Object[]) {
        if (!isRecord(entry)) {
          continue;
        }
        const e = entry as Record<string, Object>;
        items.push({
          id: textValue(e['id']),
          title: textValue(e['title']),
          courseName: textValue(e['courseName']),
          status: textValue(e['status']) as ChaoxingTaskStatus,
          statusText: textValue(e['statusText']),
          at: Number(e['at']),
          estimated: e['estimated'] === true,
          unread: e['unread'] === true,
          url: textValue(e['url']),
          canonicalUrl: textValue(e['canonicalUrl'])
        });
      }
      return {
        items: items,
        cursor: textValue(obj['cursor']),
        fetchedAt: Number(obj['fetchedAt'])
      };
    } catch (e) {
      return null;
    }
  }

  static saveSectionCache(section: ChaoxingSection, data: ChaoxingPageData): void {
    const items: Record<string, Object>[] = [];
    for (const item of data.items) {
      items.push({
        'id': item.id,
        'title': item.title,
        'courseName': item.courseName,
        'status': item.status,
        'statusText': item.statusText,
        'at': item.at,
        'estimated': item.estimated,
        'unread': item.unread,
        'url': item.url,
        'canonicalUrl': item.canonicalUrl
      });
    }
    const payload: Record<string, Object> = {
      'items': items,
      'cursor': data.cursor,
      'fetchedAt': data.fetchedAt
    };
    Prefs.putString(ChaoxingService.cacheKey(section), JSON.stringify(payload));
  }

  static clearCache(): void {
    Prefs.remove(ChaoxingService.cacheKey(ChaoxingSection.Courses));
    Prefs.remove(ChaoxingService.cacheKey(ChaoxingSection.Assignments));
    Prefs.remove(ChaoxingService.cacheKey(ChaoxingSection.Exams));
    Prefs.remove(ChaoxingService.cacheKey(ChaoxingSection.Notices));
  }

  static cacheSizeBytes(): number {
    const sections: ChaoxingSection[] = [
      ChaoxingSection.Courses, ChaoxingSection.Assignments, ChaoxingSection.Exams, ChaoxingSection.Notices
    ];
    let total = 0;
    for (const s of sections) {
      total += Prefs.getString(ChaoxingService.cacheKey(s), '').length * 2;
    }
    return total;
  }
}