import {
  NoticeColumn,
  NoticeDetail,
  NoticeJson,
  NoticePageData,
  NoticeSearchGroup,
  PortalNotice
} from '../model/Notice';

/**
 * 移动校园通知公告解析，对齐原版 mobile_campus_notice_service.dart 中的
 * MobileCampusNoticeParser（列表、栏目摘要、搜索结果分组、正文详情）。
 */
export class NoticeParser {
  private static ensureSuccess(raw: Record<string, Object>): void {
    const state = raw['msgState'];
    if (state !== undefined && state !== null && `${state as Object}` !== '1') {
      const msg = NoticeJson.str(raw, 'msg');
      throw new Error(msg.length > 0 ? msg : '移动校园服务请求失败');
    }
    const code = raw['errcode'];
    if (code !== undefined && code !== null && `${code as Object}` !== '0') {
      const msg = NoticeJson.str(raw, 'errmsg');
      throw new Error(msg.length > 0 ? msg : '移动校园服务请求失败');
    }
  }

  static parsePage(raw: Record<string, Object>, offset: number, limit: number): NoticePageData {
    NoticeParser.ensureSuccess(raw);
    const rows = raw['messageList'];
    if (!Array.isArray(rows)) {
      throw new Error('公告列表格式异常');
    }
    const page = new NoticePageData();
    page.pageNumber = offset;
    const totalPages = NoticeJson.int(raw, 'totalPages');
    const serverLimit = NoticeJson.int(raw, 'limit');
    const effectiveLimit = serverLimit > 0 ? serverLimit : limit;
    page.pageSize = effectiveLimit;
    page.totalSize = totalPages <= 0 ? 0 : totalPages * effectiveLimit;
    const items: PortalNotice[] = [];
    for (const row of rows as Object[]) {
      if (row === null || row === undefined || typeof row !== 'object' || Array.isArray(row)) {
        continue;
      }
      const item = row as Record<string, Object>;
      const notice = new PortalNotice();
      notice.id = NoticeJson.str(item, 'messageId');
      notice.title = NoticeJson.str(item, 'theme');
      notice.department = NoticeJson.str(item, 'messageFrom');
      notice.publishedAt = NoticeParser.formatEpoch(NoticeJson.int(item, 'createTime'));
      notice.column = NoticeJson.str(item, 'tagName');
      notice.tagId = NoticeJson.str(item, 'tagId');
      notice.pinned = NoticeJson.int(item, 'isTop') === 1;
      notice.read = NoticeJson.int(item, 'isRead') === 1;
      if (notice.id.length > 0 && notice.title.length > 0) {
        items.push(notice);
      }
    }
    page.items = items;
    return page;
  }

  static parseColumns(raw: Record<string, Object>): NoticeColumn[] {
    NoticeParser.ensureSuccess(raw);
    const rows = raw['messageSummary'];
    if (!Array.isArray(rows)) {
      throw new Error('栏目摘要格式异常');
    }
    const out: NoticeColumn[] = [];
    for (const row of rows as Object[]) {
      if (row === null || row === undefined || typeof row !== 'object' || Array.isArray(row)) {
        continue;
      }
      const item = row as Record<string, Object>;
      if (NoticeJson.int(item, 'type') === 2) {
        continue;
      }
      const column = new NoticeColumn();
      column.tagId = NoticeJson.str(item, 'tagId');
      column.tagName = NoticeJson.str(item, 'tagName');
      if (column.tagId.length > 0 && column.tagName.length > 0) {
        out.push(column);
      }
    }
    return out;
  }

  static parseSearchGroups(raw: Record<string, Object>): NoticeSearchGroup[] {
    NoticeParser.ensureSuccess(raw);
    const rows = raw['list'];
    if (!Array.isArray(rows)) {
      throw new Error('公告搜索格式异常');
    }
    const out: NoticeSearchGroup[] = [];
    for (const row of rows as Object[]) {
      if (row === null || row === undefined || typeof row !== 'object' || Array.isArray(row)) {
        continue;
      }
      const item = row as Record<string, Object>;
      if (NoticeJson.int(item, 'type') === 2) {
        continue;
      }
      const group = new NoticeSearchGroup();
      group.tagId = NoticeJson.str(item, 'tagId');
      group.tagName = NoticeJson.str(item, 'tagName');
      group.count = NoticeJson.int(item, 'cnt');
      group.latestTitle = NoticeJson.str(item, 'theme');
      group.type = NoticeJson.str(item, 'typeCode');
      if (group.tagId.length > 0 && group.tagName.length > 0 && group.latestTitle.length > 0) {
        out.push(group);
      }
    }
    return out;
  }

  static parseDetail(raw: Record<string, Object>): NoticeDetail {
    NoticeParser.ensureSuccess(raw);
    const info = raw['messageInfo'];
    if (info === undefined || info === null || typeof info !== 'object' || Array.isArray(info)) {
      throw new Error('公告正文格式异常');
    }
    const fields = info as Record<string, Object>;
    const detail = new NoticeDetail();
    detail.messageId = NoticeJson.str(fields, 'messageId');
    detail.tagId = NoticeJson.str(fields, 'tagId');
    detail.title = NoticeJson.str(fields, 'theme');
    detail.department = NoticeJson.str(fields, 'messageFrom');
    detail.publishedAt = NoticeParser.formatEpoch(NoticeJson.int(fields, 'createTime'));
    detail.contentHtml = NoticeJson.str(fields, 'content');
    detail.read = NoticeJson.int(fields, 'isRead') === 1;
    return detail;
  }

  /** 东八区毫秒时间戳 → YYYY-MM-DD HH:mm（与原版一致）。 */
  static formatEpoch(milliseconds: number): string {
    if (milliseconds <= 0) {
      return '';
    }
    const d = new Date(milliseconds + 8 * 3600 * 1000);
    const y = d.getUTCFullYear();
    const mo = NoticeParser.two(d.getUTCMonth() + 1);
    const day = NoticeParser.two(d.getUTCDate());
    const hh = NoticeParser.two(d.getUTCHours());
    const mm = NoticeParser.two(d.getUTCMinutes());
    return `${y}-${mo}-${day} ${hh}:${mm}`;
  }

  private static two(v: number): string {
    return v < 10 ? `0${v}` : `${v}`;
  }
}