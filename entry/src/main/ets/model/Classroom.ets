/**
 * 空教室查询数据模型（对齐原项目 lib/apps/classroom_usage/classroom_usage_models.dart）。
 */

export enum RoomUsageStatus {
  FREE = 'FREE',
  OCCUPIED = 'OCCUPIED',
  UNKNOWN = 'UNKNOWN'
}

export enum RoomOccupancyEventType {
  TIMETABLE = 'TIMETABLE',
  BOOKING = 'BOOKING',
  EXAM = 'EXAM',
  OTHER = 'OTHER'
}

/** 两级位置节点：校区（LEVEL1） -> 教学楼/区域。 */
export class RoomLocationNode {
  id: string = '';
  name: string = '';
  level: string = '';
  children: RoomLocationNode[] = [];

  findById(targetId: string): RoomLocationNode | null {
    if (this.id === targetId) {
      return this;
    }
    for (const child of this.children) {
      const hit = child.findById(targetId);
      if (hit !== null) {
        return hit;
      }
    }
    return null;
  }

  flatten(): RoomLocationNode[] {
    const out: RoomLocationNode[] = [this];
    for (const child of this.children) {
      for (const node of child.flatten()) {
        out.push(node);
      }
    }
    return out;
  }

  toJson(): Record<string, Object> {
    const out: Record<string, Object> = {
      'id': this.id,
      'name': this.name,
      'level': this.level
    };
    if (this.children.length > 0) {
      const arr: Object[] = [];
      for (const child of this.children) {
        arr.push(child.toJson());
      }
      out['children'] = arr;
    }
    return out;
  }
}

/** 空教室列表条目。 */
export class RoomUsageItem {
  id: string = '';
  name: string = '';
  campusName: string = '';
  buildingName: string = '';
  status: string = '';
  beginTime: string = '';
  endTime: string = '';
  capacity: string = '';

  displayStatus(): RoomUsageStatus {
    const normalized = this.status.toLowerCase();
    if (normalized.indexOf('free') >= 0 ||
      normalized.indexOf('available') >= 0 ||
      normalized.indexOf('idle') >= 0 ||
      normalized.indexOf('空闲') >= 0 ||
      normalized.indexOf('未使用') >= 0 ||
      normalized.indexOf('未预约') >= 0 ||
      normalized.indexOf('可预约') >= 0) {
      return RoomUsageStatus.FREE;
    }
    if (normalized.indexOf('occupied') >= 0 ||
      normalized.indexOf('booked') >= 0 ||
      normalized.indexOf('busy') >= 0 ||
      normalized.indexOf('占用') >= 0 ||
      normalized.indexOf('使用中') >= 0) {
      return RoomUsageStatus.OCCUPIED;
    }
    return RoomUsageStatus.UNKNOWN;
  }

  locationText(): string {
    const parts: string[] = [];
    if (this.campusName.length > 0) {
      parts.push(this.campusName);
    }
    if (this.buildingName.length > 0 && this.buildingName !== this.campusName) {
      parts.push(this.buildingName);
    }
    return parts.join(' ');
  }
}

/** 空教室分页搜索结果。 */
export class RoomUsageSearchPage {
  items: RoomUsageItem[] = [];
  totalCount: number = 0;
  pageIndex: number = 1;
  pageSize: number = 0;

  hasMore(): boolean {
    return this.pageSize > 0 && this.pageIndex * this.pageSize < this.totalCount;
  }
}

/** 单教室某个日期的一条占用记录。 */
export class RoomOccupancyEvent {
  id: string = '';
  title: string = '';
  date: string = '';
  startTime: Date = new Date();
  endTime: Date = new Date();
  type: RoomOccupancyEventType = RoomOccupancyEventType.OTHER;
  beginSlot: number | null = null;
  endSlot: number | null = null;
  teachers: string[] = [];
  organizerName: string = '';
  departmentName: string = '';

  private two(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  timeRangeLabel(): string {
    return `${this.two(this.startTime.getHours())}:${this.two(this.startTime.getMinutes())}–` +
      `${this.two(this.endTime.getHours())}:${this.two(this.endTime.getMinutes())}`;
  }

  slotLabel(): string {
    if (this.beginSlot !== null && this.endSlot !== null) {
      return this.beginSlot === this.endSlot ? `第 ${this.beginSlot} 节` : `第 ${this.beginSlot}–${this.endSlot} 节`;
    }
    if (this.beginSlot !== null) {
      return `第 ${this.beginSlot} 节`;
    }
    return '';
  }
}

/** 一次教室查询提交的筛选条件快照。 */
export class RoomQuery {
  date: string = '';
  beginTime: string = '';
  endTime: string = '';
  buildingId: string = '0';
  status: RoomUsageStatus | null = null;
  keyword: string = '';

  sameAs(other: RoomQuery | null): boolean {
    if (other === null) {
      return false;
    }
    return this.date === other.date &&
      this.beginTime === other.beginTime &&
      this.endTime === other.endTime &&
      this.buildingId === other.buildingId &&
      this.status === other.status &&
      this.keyword === other.keyword;
  }
}