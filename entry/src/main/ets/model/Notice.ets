/** 通知公告模型，对齐原版 portal_notices 的 PortalNotice / 移动校园解析结果。 */
export class PortalNotice {
  id: string = '';
  title: string = '';
  department: string = '';
  publishedAt: string = '';
  column: string = '';
  tagId: string = '';
  pinned: boolean = false;
  read: boolean = false;

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['id'] = this.id;
    o['title'] = this.title;
    o['department'] = this.department;
    o['publishedAt'] = this.publishedAt;
    o['column'] = this.column;
    o['tagId'] = this.tagId;
    o['pinned'] = this.pinned;
    o['read'] = this.read;
    return o;
  }

  static fromJson(raw: Record<string, Object>): PortalNotice {
    const n = new PortalNotice();
    n.id = NoticeJson.str(raw, 'id');
    n.title = NoticeJson.str(raw, 'title');
    n.department = NoticeJson.str(raw, 'department');
    n.publishedAt = NoticeJson.str(raw, 'publishedAt');
    n.column = NoticeJson.str(raw, 'column');
    n.tagId = NoticeJson.str(raw, 'tagId');
    n.pinned = raw['pinned'] === true;
    n.read = raw['read'] === true;
    return n;
  }

  clone(): PortalNotice {
    return PortalNotice.fromJson(this.toJson());
  }
}

export class NoticeColumn {
  tagId: string = '';
  tagName: string = '';

  toJson(): Record<string, Object> {
    const o: Record<string, Object> = {};
    o['tagId'] = this.tagId;
    o['tagName'] = this.tagName;
    return o;
  }

  static fromJson(raw: Record<string, Object>): NoticeColumn {
    const c = new NoticeColumn();
    c.tagId = NoticeJson.str(raw, 'tagId');
    c.tagName = NoticeJson.str(raw, 'tagName');
    return c;
  }
}

export class NoticeSearchGroup {
  tagId: string = '';
  tagName: string = '';
  count: number = 0;
  latestTitle: string = '';
  type: string = '';
}

export class NoticeDetail {
  messageId: string = '';
  tagId: string = '';
  title: string = '';
  department: string = '';
  publishedAt: string = '';
  contentHtml: string = '';
  read: boolean = false;
}

export class NoticePageData {
  items: PortalNotice[] = [];
  totalSize: number = 0;
  pageNumber: number = 0;
  pageSize: number = 10;

  hasMore(): boolean {
    if (this.totalSize > 0) {
      return this.pageNumber * this.pageSize < this.totalSize;
    }
    return this.items.length === this.pageSize;
  }
}

export class NoticeJson {
  static str(raw: Record<string, Object>, key: string): string {
    const v = raw[key];
    if (v === undefined || v === null) {
      return '';
    }
    if (typeof v === 'string') {
      return (v as string).trim();
    }
    if (typeof v === 'number' || typeof v === 'boolean') {
      return `${v as Object}`.trim();
    }
    return '';
  }

  static int(raw: Record<string, Object>, key: string): number {
    const v = raw[key];
    if (v === undefined || v === null) {
      return 0;
    }
    if (typeof v === 'number') {
      const n = v as number;
      return isNaN(n) ? 0 : Math.trunc(n);
    }
    const parsed = parseInt(`${v as Object}`.trim(), 10);
    return isNaN(parsed) ? 0 : parsed;
  }
}