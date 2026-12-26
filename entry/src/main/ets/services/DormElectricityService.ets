import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'MyCHU';
const ORIGIN: string = 'http://bd.bdfairy.cn';
const USER_AGENT: string =
  'Mozilla/5.0 (Linux; Android 12; M2012K11AC Build/SKQ1.211006.001; wv) ' +
  'AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Version/4.0 Chrome/107.0.5304.141 Mobile Safari/537.36 ' +
  'XWEB/5169 MMWEBSDK/20220903 MMWEBID/3905 ' +
  'MicroMessenger/8.0.28.2240(0x28001C35) WeChat/arm64 Weixin ' +
  'NetType/WIFI Language/zh_CN ABI/arm64';

export class ElectricError extends Error {
  code: string;
  constructor(code: string) {
    super(code);
    this.code = code;
  }
}

export interface ElectricRoom {
  id: string;
  name: string;
}

export interface ElectricFloor {
  id: string;
  name: string;
  rooms: ElectricRoom[];
}

export interface ElectricBuilding {
  id: string;
  name: string;
  group: string;
  area: string;
  floors: ElectricFloor[];
}

export interface ElectricMeter {
  comAddress: string;
  pipLineName: string;
  energyTypeName: string;
  typeName: string;
}

export interface ElectricBalance {
  yffye: string;
  bzdye: string;
  zye: string;
  zydl: string;
  dbzt: string;
  cbsj: string;
  typeName: string;
}

export interface ElectricBill {
  month: string;
  qcdl: string;
  qmdl: string;
  ydl: string;
  ydje: string;
}

export interface ElectricDaily {
  day: string;
  ydl: string;
  ydje: string;
}

interface ElectricSession {
  sid: string;
}

interface RawRoom {
  id: string;
  name: string;
}

interface RawFloor {
  id: string;
  name: string;
  rooms: RawRoom[];
}

interface RawBuilding {
  id: string;
  name: string;
  group: string;
  group_area: string;
  floors: RawFloor[];
}

interface RawCatalog {
  buildings: RawBuilding[];
}

interface RawMeter {
  comAddress: string;
  PipLineName?: string;
  EnergyTypeName?: string;
  TypeName?: string;
}

interface RawBillData {
  sj?: string;
  qcdl?: string;
  qmdl?: string;
  ydl?: string;
  ydje?: string;
}

interface RawDailyItem {
  sj?: string;
  ydl?: string;
  ydje?: string;
}

/**
 * 宿舍电费查询服务：复刻原版 DormElectricitySessionService 的匿名第三方会话流程
 * （长安大学 -> 绑定房间 -> 选择电表 -> 余额/账单/日明细）。
 * 每次查询独立会话，Cookie 仅存在内存中，不接触学校统一身份 Cookie。
 */
export class DormElectricityService {
  static parseCatalog(raw: string): ElectricBuilding[] {
    const root = JSON.parse(raw) as RawCatalog;
    const result: ElectricBuilding[] = [];
    for (const b of root.buildings) {
      const floors: ElectricFloor[] = [];
      for (const f of b.floors) {
        const rooms: ElectricRoom[] = [];
        for (const r of f.rooms) {
          rooms.push({ id: r.id, name: r.name });
        }
        floors.push({ id: f.id, name: f.name, rooms: rooms });
      }
      result.push({ id: b.id, name: b.name, group: b.group, area: b.group_area, floors: floors });
    }
    return result;
  }

  private static extractCookie(resCookies: string, session: ElectricSession): void {
    if (resCookies.length === 0) {
      return;
    }
    // 模拟器返回的是 Netscape 制表符格式（域名 子域 路径 安全 过期 名称 值），先按此解析。
    const parts = resCookies.split('\t');
    for (let i = 0; i < parts.length - 1; i++) {
      if (parts[i].trim() === 'connect.sid') {
        const v = parts[i + 1].trim();
        if (v.length > 0) {
          session.sid = 'connect.sid=' + v;
          return;
        }
      }
    }
    const idx = resCookies.indexOf('connect.sid=');
    if (idx < 0) {
      return;
    }
    let value = resCookies.substring(idx + 'connect.sid='.length);
    const semi = value.indexOf(';');
    if (semi >= 0) {
      value = value.substring(0, semi);
    }
    const comma = value.indexOf(',');
    if (comma >= 0) {
      value = value.substring(0, comma);
    }
    const trimmed = value.trim();
    if (trimmed.length > 0) {
      session.sid = 'connect.sid=' + trimmed;
    }
  }

  private static async send(
    session: ElectricSession,
    path: string,
    method: http.RequestMethod,
    refererPath: string,
    jsonBody: string,
    formBody: string
  ): Promise<string> {
    const header: Record<string, string> = {
      'User-Agent': USER_AGENT,
      'X-Requested-With': 'com.tencent.mm',
      'Accept': 'application/json, text/html, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'Referer': ORIGIN + refererPath
    };
    let body: string | undefined = undefined;
    if (jsonBody.length > 0) {
      header['Origin'] = ORIGIN;
      header['Content-Type'] = 'application/json';
      body = jsonBody;
    } else if (formBody.length > 0) {
      header['Origin'] = ORIGIN;
      header['Content-Type'] = 'application/x-www-form-urlencoded';
      body = formBody;
    }
    if (session.sid.length > 0) {
      header['Cookie'] = session.sid;
    }
    const req = http.createHttp();
    try {
      const res = await req.request(ORIGIN + path, {
        method: method,
        header: header,
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 25000,
        usingCache: false
      });
      const status = res.responseCode;
      let text: string = '';
      if (typeof res.result === 'string') {
        text = res.result;
      }
      const cookieRaw: string = res.cookies ? res.cookies : '';
      DormElectricityService.extractCookie(cookieRaw, session);
      hilog.info(0x0000, TAG, 'electric %{public}s %{public}s status=%{public}d sid=%{public}s len=%{public}d',
        path, method === http.RequestMethod.POST ? 'POST' : 'GET', status, session.sid.length > 0 ? 'yes' : 'no',
        text.length);
      if (status !== 200) {
        hilog.info(0x0000, TAG, 'electric http status=%{public}d path=%{public}s', status, path);
        throw new ElectricError('server');
      }
      if (text.charCodeAt(0) === 0xFEFF) {
        text = text.substring(1);
      }
      return text;
    } catch (e) {
      if (e instanceof ElectricError) {
        throw e;
      }
      hilog.info(0x0000, TAG, 'electric net err path=%{public}s err=%{public}s', path, JSON.stringify(e));
      throw new ElectricError('network');
    } finally {
      req.destroy();
    }
  }

  private static async selectArea(session: ElectricSession): Promise<void> {
    const areaBody = await DormElectricityService.send(
      session, '/selectarea', http.RequestMethod.POST, '/selectArea',
      '{"areaId":"65","areaName":"长安大学"}', '');
    const area = JSON.parse(areaBody) as Record<string, Object>;
    const band = area['band'] !== undefined && area['band'] !== null ? `${area['band']}` : '';
    const data = area['data'] !== undefined && area['data'] !== null ? `${area['data']}` : '';
    const bound = band === '1' || data === 'selectmeter' || data === 'selectPhoneMeter' || data === 'meter_main';
    if (bound) {
      await DormElectricityService.send(
        session, '/phonejcbd', http.RequestMethod.POST, '/selectPhoneMeter', '{}', '');
      session.sid = '';
      const retryBody = await DormElectricityService.send(
        session, '/selectarea', http.RequestMethod.POST, '/selectArea',
        '{"areaId":"65","areaName":"长安大学"}', '');
      const retry = JSON.parse(retryBody) as Record<string, Object>;
      const retryBand = retry['band'] !== undefined && retry['band'] !== null ? `${retry['band']}` : '';
      const retryData = retry['data'] !== undefined && retry['data'] !== null ? `${retry['data']}` : '';
      if (retryBand === '1' || retryData === 'selectmeter' || retryData === 'selectPhoneMeter' ||
        retryData === 'meter_main') {
        throw new ElectricError('session');
      }
    }
  }

  private static expectPath(body: string, key: string, expected: string): void {
    const obj = JSON.parse(body) as Record<string, Object>;
    const value = obj[key] !== undefined && obj[key] !== null ? `${obj[key]}` : '';
    if (value !== expected && value !== expected.replace('/', '')) {
      hilog.info(0x0000, TAG, 'electric expectPath key=%{public}s value=%{public}s body=%{public}s',
        key, value, body.length > 160 ? body.substring(0, 160) : body);
      throw new ElectricError('empty');
    }
  }

  static async resolveRoom(roomId: string, buildingInfo: string): Promise<ElectricMeter[]> {
    const session: ElectricSession = { sid: '' };
    await DormElectricityService.selectArea(session);
    const loginBody = '{"buildingID":"' + roomId + '","buildingInfo":' + JSON.stringify(buildingInfo) + '}';
    const loginRes = await DormElectricityService.send(
      session, '/login', http.RequestMethod.POST, '/login', loginBody, '');
    DormElectricityService.expectPath(loginRes, 'href', '/selectmeter');
    const html = await DormElectricityService.send(
      session, '/selectmeter', http.RequestMethod.GET, '/selectmeter', '', '');
    const marker = "const data = ref(JSON.parse('";
    const start = html.indexOf(marker);
    if (start < 0) {
      hilog.info(0x0000, TAG, 'electric selectmeter no marker head=%{public}s',
        html.substring(0, html.length > 220 ? 220 : html.length).split('\n').join(' '));
      return [];
    }
    const from = start + marker.length;
    const end = html.indexOf("'))", from);
    if (end < 0) {
      return [];
    }
    const raw = html.substring(from, end);
    const list = JSON.parse(raw) as RawMeter[];
    const meters: ElectricMeter[] = [];
    for (const m of list) {
      if (m.comAddress !== undefined && m.comAddress.length > 0) {
        meters.push({
          comAddress: m.comAddress,
          pipLineName: m.PipLineName !== undefined ? m.PipLineName : '',
          energyTypeName: m.EnergyTypeName !== undefined ? m.EnergyTypeName : '电',
          typeName: m.TypeName !== undefined ? m.TypeName : '电能表'
        });
      }
    }
    return meters;
  }

  private static async bindMeter(session: ElectricSession, meter: string): Promise<void> {
    await DormElectricityService.selectArea(session);
    const selectBody = '{"comAddress":"' + meter + '","hidType":"电表","room":""}';
    const selectRes = await DormElectricityService.send(
      session, '/selectmeter', http.RequestMethod.POST, '/login', selectBody, '');
    DormElectricityService.expectPath(selectRes, 'url', '/meter_main');
    await DormElectricityService.send(session, '/meter_main', http.RequestMethod.GET, '/selectmeter', '', '');
  }

  private static readRef(html: string, name: string): string {
    const marker = "const " + name + " = ref('";
    const start = html.indexOf(marker);
    if (start < 0) {
      return '';
    }
    const from = start + marker.length;
    const end = html.indexOf("')", from);
    if (end < 0) {
      return '';
    }
    return html.substring(from, end);
  }

  /** 读取电表余额与状态。 */
  static async queryBalance(meter: string): Promise<ElectricBalance> {
    const session: ElectricSession = { sid: '' };
    await DormElectricityService.selectArea(session);
    await DormElectricityService.bindMeter(session, meter);
    const html = await DormElectricityService.send(
      session, '/meter_main', http.RequestMethod.GET, '/selectmeter', '', '');
    const balance: ElectricBalance = {
      yffye: DormElectricityService.readRef(html, 'yffye'),
      bzdye: DormElectricityService.readRef(html, 'bzdye'),
      zye: DormElectricityService.readRef(html, 'zye'),
      zydl: DormElectricityService.readRef(html, 'zydl'),
      dbzt: DormElectricityService.readRef(html, 'dbzt'),
      cbsj: DormElectricityService.readRef(html, 'cbsj'),
      typeName: DormElectricityService.readRef(html, 'TypeName')
    };
    if (balance.zye.length === 0 && balance.yffye.length === 0) {
      throw new ElectricError('malformed');
    }
    return balance;
  }

  /** 读取某月电费账单（electicbill POST 返回 data 对象）。 */
  static async queryBill(meter: string, month: string): Promise<ElectricBill> {
    const session: ElectricSession = { sid: '' };
    await DormElectricityService.selectArea(session);
    await DormElectricityService.bindMeter(session, meter);
    await DormElectricityService.send(session, '/electricbill', http.RequestMethod.GET, '/meter_main', '', '');
    const body = '{"month":"' + month + '","comAddress":"' + meter + '"}';
    const res = await DormElectricityService.send(
      session, '/electricbill', http.RequestMethod.POST, '/electricbill', body, '');
    const root = JSON.parse(res) as Record<string, Object>;
    const data = root['data'] as RawBillData | undefined;
    if (data === undefined) {
      throw new ElectricError('malformed');
    }
    return {
      month: data.sj !== undefined ? data.sj : month,
      qcdl: data.qcdl !== undefined ? data.qcdl : '',
      qmdl: data.qmdl !== undefined ? data.qmdl : '',
      ydl: data.ydl !== undefined ? data.ydl : '',
      ydje: data.ydje !== undefined ? data.ydje : ''
    };
  }

  /** 读取某月每日用电明细。 */
  static async queryDaily(meter: string, month: string): Promise<ElectricDaily[]> {
    const session: ElectricSession = { sid: '' };
    await DormElectricityService.selectArea(session);
    await DormElectricityService.bindMeter(session, meter);
    const form = `month=${encodeURIComponent(month)}&comAddress=${encodeURIComponent(meter)}`;
    const html = await DormElectricityService.send(
      session, '/electricdetail', http.RequestMethod.POST, '/meter_main', '', form);
    const marker = "const comments = ref(JSON.parse('";
    const start = html.indexOf(marker);
    if (start < 0) {
      return [];
    }
    const from = start + marker.length;
    const end = html.indexOf("'))", from);
    if (end < 0) {
      return [];
    }
    const list = JSON.parse(html.substring(from, end)) as RawDailyItem[];
    const days: ElectricDaily[] = [];
    for (const item of list) {
      const sj = item.sj !== undefined ? item.sj : '';
      let day = sj;
      if (sj.length === 8) {
        day = `${sj.substring(6, 8)}日`;
      }
      days.push({
        day: day,
        ydl: item.ydl !== undefined ? item.ydl : '0',
        ydje: item.ydje !== undefined ? item.ydje : '0'
      });
    }
    return days;
  }
}