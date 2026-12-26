import {
  RoomLocationNode,
  RoomOccupancyEvent,
  RoomOccupancyEventType,
  RoomUsageItem,
  RoomUsageSearchPage
} from '../model/Classroom';

function two(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

function formatDate(date: Date): string {
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}

/**
 * 空教室接口解析（对齐原项目 classroom_usage_models.dart）。
 * 兼容 list / {data: []} / {data: {list|records|rows|items: []}} / {list|records|rows|items: []}。
 */
export class RoomisParser {
  private static asRecord(value: Object | undefined | null): Record<string, Object> | null {
    if (value === undefined || value === null || typeof value !== 'object' || Array.isArray(value)) {
      return null;
    }
    return value as Record<string, Object>;
  }

  private static strField(map: Record<string, Object>, key: string): string {
    const value = map[key];
    if (typeof value === 'string') {
      return value as string;
    }
    if (typeof value === 'number') {
      return `${value as number}`;
    }
    return '';
  }

  private static intField(map: Record<string, Object>, key: string): number | null {
    const value = map[key];
    if (typeof value === 'number') {
      const n = value as number;
      return isNaN(n) ? null : Math.trunc(n);
    }
    if (typeof value === 'string') {
      const parsed = parseInt(value as string, 10);
      return isNaN(parsed) ? null : parsed;
    }
    return null;
  }

  private static decode(body: string): Object {
    let raw = body;
    if (raw.length > 0 && raw.charCodeAt(0) === 0xFEFF) {
      raw = raw.substring(1);
    }
    try {
      return JSON.parse(raw) as Object;
    } catch (e) {
      throw new Error('教室接口未返回 JSON');
    }
  }

  private static extractList(body: string): Object[] {
    const decoded = RoomisParser.decode(body);
    if (Array.isArray(decoded)) {
      return decoded as Object[];
    }
    const root = RoomisParser.asRecord(decoded);
    if (root === null) {
      throw new Error('教室接口返回结构异常');
    }
    const data = root['data'];
    if (Array.isArray(data)) {
      return data as Object[];
    }
    const dataRecord = RoomisParser.asRecord(data);
    if (dataRecord !== null) {
      const keys: string[] = ['list', 'records', 'rows', 'items'];
      for (const key of keys) {
        const nested = dataRecord[key];
        if (Array.isArray(nested)) {
          return nested as Object[];
        }
      }
    }
    const topKeys: string[] = ['list', 'records', 'rows', 'items'];
    for (const key of topKeys) {
      const nested = root[key];
      if (Array.isArray(nested)) {
        return nested as Object[];
      }
    }
    throw new Error('教室接口缺少 data 列表');
  }

  private static parseLocationNode(map: Record<string, Object>): RoomLocationNode | null {
    let id = RoomisParser.strField(map, 'id');
    if (id.length === 0) {
      id = RoomisParser.strField(map, 'locationId');
    }
    let name = RoomisParser.strField(map, 'name').trim();
    if (name.length === 0) {
      name = RoomisParser.strField(map, 'buildingName').trim();
    }
    if (name.length === 0) {
      name = RoomisParser.strField(map, 'title').trim();
    }
    if (id.length === 0 || name.length === 0) {
      return null;
    }
    const node = new RoomLocationNode();
    node.id = id;
    node.name = name;
    node.level = RoomisParser.strField(map, 'level').trim();
    const rawChildren = map['children'];
    if (Array.isArray(rawChildren)) {
      for (const item of rawChildren as Object[]) {
        const childRecord = RoomisParser.asRecord(item);
        if (childRecord === null) {
          continue;
        }
        const child = RoomisParser.parseLocationNode(childRecord);
        if (child !== null) {
          node.children.push(child);
        }
      }
    }
    return node;
  }

  /** 解析 /api/user/locations 返回的校区-楼栋树。 */
  static parseLocations(body: string): RoomLocationNode[] {
    const raw = RoomisParser.extractList(body);
    const out: RoomLocationNode[] = [];
    for (const item of raw) {
      const record = RoomisParser.asRecord(item);
      if (record === null) {
        continue;
      }
      const node = RoomisParser.parseLocationNode(record);
      if (node !== null) {
        out.push(node);
      }
    }
    return out;
  }

  /** 从缓存 JSON 恢复校区-楼栋树。 */
  static parseCachedLocations(body: string): RoomLocationNode[] {
    if (body.trim().length === 0) {
      return [];
    }
    try {
      const decoded = JSON.parse(body) as Object;
      const record = RoomisParser.asRecord(decoded);
      if (record === null) {
        return [];
      }
      const raw = record['campuses'];
      if (!Array.isArray(raw)) {
        return [];
      }
      const out: RoomLocationNode[] = [];
      for (const item of raw as Object[]) {
        const itemRecord = RoomisParser.asRecord(item);
        if (itemRecord === null) {
          continue;
        }
        const node = RoomisParser.parseLocationNode(itemRecord);
        if (node !== null) {
          out.push(node);
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  static serializeLocations(campuses: RoomLocationNode[]): string {
    const arr: Object[] = [];
    for (const campus of campuses) {
      arr.push(campus.toJson());
    }
    const root: Record<string, Object> = { 'campuses': arr };
    return JSON.stringify(root);
  }

  private static parseUsageItem(map: Record<string, Object>): RoomUsageItem | null {
    let id = RoomisParser.strField(map, 'id');
    if (id.length === 0) {
      id = RoomisParser.strField(map, 'roomId');
    }
    if (id.length === 0) {
      id = RoomisParser.strField(map, 'locationId');
    }
    let name = RoomisParser.strField(map, 'name').trim();
    if (name.length === 0) {
      name = RoomisParser.strField(map, 'roomName').trim();
    }
    if (name.length === 0) {
      name = RoomisParser.strField(map, 'title').trim();
    }
    if (id.length === 0 || name.length === 0) {
      return null;
    }
    let campusFromLocation = '';
    let buildingFromLocation = '';
    const location = RoomisParser.asRecord(map['location']);
    if (location !== null) {
      const locationLevel = RoomisParser.strField(location, 'level').trim();
      const locationName = RoomisParser.strField(location, 'name').trim();
      const parent = RoomisParser.asRecord(location['parent']);
      const parentName = parent !== null ? RoomisParser.strField(parent, 'name').trim() : '';
      if (locationLevel === 'LEVEL1') {
        campusFromLocation = locationName;
      } else {
        buildingFromLocation = locationName;
        campusFromLocation = parentName;
      }
    }
    const item = new RoomUsageItem();
    item.id = id;
    item.name = name;
    item.status = RoomisParser.strField(map, 'status');
    item.campusName = campusFromLocation.length > 0 ? campusFromLocation :
      RoomisParser.strField(map, 'campusName').trim();
    if (buildingFromLocation.length > 0) {
      item.buildingName = buildingFromLocation;
    } else {
      let building = RoomisParser.strField(map, 'buildingName').trim();
      if (building.length === 0) {
        building = RoomisParser.strField(map, 'locationName').trim();
      }
      if (building.length === 0) {
        building = RoomisParser.strField(map, 'level2Location').trim();
      }
      item.buildingName = building;
    }
    let beginTime = RoomisParser.strField(map, 'beginTime');
    if (beginTime.length === 0) {
      beginTime = RoomisParser.strField(map, 'startTime');
    }
    item.beginTime = beginTime;
    item.endTime = RoomisParser.strField(map, 'endTime');
    let capacity = RoomisParser.strField(map, 'capacity');
    if (capacity.length === 0) {
      capacity = RoomisParser.strField(map, 'num');
    }
    item.capacity = capacity;
    return item;
  }

  /** 解析分页教室列表。 */
  static parseSearchPage(body: string): RoomUsageSearchPage {
    const decoded = RoomisParser.decode(body);
    const raw = RoomisParser.extractList(body);
    const items: RoomUsageItem[] = [];
    for (const item of raw) {
      const record = RoomisParser.asRecord(item);
      if (record === null) {
        continue;
      }
      const parsed = RoomisParser.parseUsageItem(record);
      if (parsed !== null) {
        items.push(parsed);
      }
    }
    const page = new RoomUsageSearchPage();
    page.items = items;
    page.totalCount = items.length;
    page.pageIndex = 1;
    page.pageSize = items.length;
    const root = RoomisParser.asRecord(decoded);
    if (root !== null) {
      const pagination = RoomisParser.asRecord(root['pagination']);
      if (pagination !== null) {
        const total = RoomisParser.intField(pagination, 'totalCount');
        if (total !== null) {
          page.totalCount = total;
        }
        const pageIndex = RoomisParser.intField(pagination, 'pageIndex');
        if (pageIndex !== null) {
          page.pageIndex = pageIndex;
        }
        const pageSize = RoomisParser.intField(pagination, 'pageSize');
        if (pageSize !== null) {
          page.pageSize = pageSize;
        }
      }
    }
    return page;
  }

  private static parseEast8DateTime(raw: string): Date {
    const m = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?/.exec(raw);
    const hasZone = /[zZ]$|[+-]\d{2}:?\d{2}$/.test(raw);
    if (m !== null) {
      if (hasZone) {
        const utcMs = Date.parse(raw);
        if (!isNaN(utcMs)) {
          const d = new Date(utcMs + 8 * 3600 * 1000);
          return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(),
            d.getUTCHours(), d.getUTCMinutes(), d.getUTCSeconds());
        }
      }
      return new Date(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10),
        parseInt(m[4], 10), parseInt(m[5], 10), m[6] !== undefined ? parseInt(m[6], 10) : 0);
    }
    const parsed = Date.parse(raw);
    if (isNaN(parsed)) {
      throw new Error('教室占用记录时间格式异常');
    }
    return new Date(parsed);
  }

  private static parseEventType(map: Record<string, Object>): RoomOccupancyEventType {
    const raw = RoomisParser.strField(map, 'eventType').toUpperCase();
    if (raw === 'TIMETABLE' || map['timetableEvent'] === true) {
      return RoomOccupancyEventType.TIMETABLE;
    }
    if (raw === 'EXAM' || map['examEvent'] === true) {
      return RoomOccupancyEventType.EXAM;
    }
    if (raw === 'BOOKING' || map['bookingEvent'] === true) {
      return RoomOccupancyEventType.BOOKING;
    }
    return RoomOccupancyEventType.OTHER;
  }

  private static parseEvent(map: Record<string, Object>): RoomOccupancyEvent | null {
    const rawStart = RoomisParser.strField(map, 'start');
    const rawEnd = RoomisParser.strField(map, 'end');
    if (rawStart.length === 0 || rawEnd.length === 0) {
      return null;
    }
    const startTime = RoomisParser.parseEast8DateTime(rawStart);
    const endTime = RoomisParser.parseEast8DateTime(rawEnd);
    const event = new RoomOccupancyEvent();
    event.id = RoomisParser.strField(map, 'id');
    const rawTitle = RoomisParser.strField(map, 'title').trim();
    event.title = rawTitle.length > 0 ? rawTitle : '已占用';
    const rawDate = RoomisParser.strField(map, 'date').trim();
    event.date = rawDate.length > 0 ? rawDate : formatDate(startTime);
    event.startTime = startTime;
    event.endTime = endTime;
    event.type = RoomisParser.parseEventType(map);

    let beginSlot = RoomisParser.intField(map, 'beginSlot');
    if (beginSlot === null) {
      beginSlot = RoomisParser.intField(map, 'slotOfDay');
    }
    let endSlot = RoomisParser.intField(map, 'endSlot');
    if (endSlot === null) {
      endSlot = beginSlot;
    }
    event.beginSlot = beginSlot;
    event.endSlot = endSlot;

    const rawTeachers = map['teachersName'];
    if (Array.isArray(rawTeachers)) {
      for (const item of rawTeachers as Object[]) {
        if (typeof item === 'string') {
          const trimmed = (item as string).trim();
          if (trimmed.length > 0 && event.teachers.indexOf(trimmed) < 0) {
            event.teachers.push(trimmed);
          }
        }
      }
    } else {
      const rawTeacherObjects = map['teachers'];
      if (Array.isArray(rawTeacherObjects)) {
        for (const item of rawTeacherObjects as Object[]) {
          const record = RoomisParser.asRecord(item);
          if (record === null) {
            continue;
          }
          const name = RoomisParser.strField(record, 'name').trim();
          if (name.length > 0 && event.teachers.indexOf(name) < 0) {
            event.teachers.push(name);
          }
        }
      }
    }
    event.organizerName = RoomisParser.strField(map, 'organizerName').trim();
    event.departmentName = RoomisParser.strField(map, 'departmentName').trim();
    return event;
  }

  /** 解析 /api/booking/spaces/{id}/events 返回的单教室占用记录列表。 */
  static parseOccupancyEvents(body: string): RoomOccupancyEvent[] {
    const raw = RoomisParser.extractList(body);
    const out: RoomOccupancyEvent[] = [];
    for (const item of raw) {
      const record = RoomisParser.asRecord(item);
      if (record === null) {
        continue;
      }
      try {
        const event = RoomisParser.parseEvent(record);
        if (event !== null) {
          out.push(event);
        }
      } catch (e) {
        // 单条异常记录跳过，避免整页不可用
      }
    }
    return out;
  }

  private static sameTeachers(a: RoomOccupancyEvent, b: RoomOccupancyEvent): boolean {
    if (a.teachers.length > 0 || b.teachers.length > 0) {
      if (a.teachers.length !== b.teachers.length) {
        return false;
      }
      for (let i = 0; i < a.teachers.length; i++) {
        if (a.teachers[i] !== b.teachers[i]) {
          return false;
        }
      }
      return true;
    }
    return a.organizerName === b.organizerName;
  }

  private static canMerge(prev: RoomOccupancyEvent, next: RoomOccupancyEvent): boolean {
    if (prev.type !== RoomOccupancyEventType.TIMETABLE || next.type !== RoomOccupancyEventType.TIMETABLE) {
      return false;
    }
    if (prev.date !== next.date || prev.title !== next.title) {
      return false;
    }
    if (!RoomisParser.sameTeachers(prev, next)) {
      return false;
    }
    if (prev.endSlot !== null && next.beginSlot !== null && prev.beginSlot !== null) {
      return next.beginSlot >= prev.beginSlot && next.beginSlot <= prev.endSlot + 1;
    }
    return next.startTime.getTime() >= prev.startTime.getTime() &&
      next.startTime.getTime() - prev.endTime.getTime() <= 25 * 60 * 1000;
  }

  private static minNullable(a: number | null, b: number | null): number | null {
    if (a === null) {
      return b;
    }
    if (b === null) {
      return a;
    }
    return a < b ? a : b;
  }

  private static maxNullable(a: number | null, b: number | null): number | null {
    if (a === null) {
      return b;
    }
    if (b === null) {
      return a;
    }
    return a > b ? a : b;
  }

  /** 合并同一日期、同一课程、同教师的相邻节次。 */
  static mergeAdjacentRoomEvents(events: RoomOccupancyEvent[]): RoomOccupancyEvent[] {
    if (events.length <= 1) {
      return events.slice();
    }
    const sorted = events.slice();
    sorted.sort((a: RoomOccupancyEvent, b: RoomOccupancyEvent) => {
      const startCompare = a.startTime.getTime() - b.startTime.getTime();
      return startCompare !== 0 ? startCompare : a.endTime.getTime() - b.endTime.getTime();
    });
    const merged: RoomOccupancyEvent[] = [sorted[0]];
    for (let i = 1; i < sorted.length; i++) {
      const prev = merged[merged.length - 1];
      const next = sorted[i];
      if (RoomisParser.canMerge(prev, next)) {
        const combined = new RoomOccupancyEvent();
        combined.id = prev.id;
        combined.title = prev.title;
        combined.date = prev.date;
        combined.startTime = prev.startTime;
        combined.endTime = next.endTime.getTime() > prev.endTime.getTime() ? next.endTime : prev.endTime;
        combined.type = prev.type;
        combined.beginSlot = RoomisParser.minNullable(prev.beginSlot, next.beginSlot);
        combined.endSlot = RoomisParser.maxNullable(prev.endSlot, next.endSlot);
        const teachers: string[] = prev.teachers.slice();
        for (const teacher of next.teachers) {
          if (teachers.indexOf(teacher) < 0) {
            teachers.push(teacher);
          }
        }
        combined.teachers = teachers;
        combined.organizerName = prev.organizerName.length > 0 ? prev.organizerName : next.organizerName;
        combined.departmentName = prev.departmentName.length > 0 ? prev.departmentName : next.departmentName;
        merged[merged.length - 1] = combined;
      } else {
        merged.push(next);
      }
    }
    return merged;
  }
}