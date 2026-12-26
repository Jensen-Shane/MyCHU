import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { promptAction, router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import {
  DormElectricityService,
  ElectricBalance,
  ElectricBill,
  ElectricBuilding,
  ElectricDaily,
  ElectricError,
  ElectricFloor,
  ElectricMeter,
  ElectricRoom
} from '../services/DormElectricityService';

const TAG: string = 'MyCHU';

function currentMonth(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = now.getMonth() + 1;
  return `${y}-${m < 10 ? '0' + m : m}`;
}

function shiftMonth(month: string, delta: number): string {
  const parts = month.split('-');
  if (parts.length !== 2) {
    return currentMonth();
  }
  let y = Number(parts[0]);
  let m = Number(parts[1]) + delta;
  if (m < 1) {
    m = 12;
    y -= 1;
  } else if (m > 12) {
    m = 1;
    y += 1;
  }
  return `${y}-${m < 10 ? '0' + m : m}`;
}

/**
 * 宿舍电费（只保留渭水校区楼栋）：
 * 选择渭水校区 → 楼栋 → 楼层 → 房间，查询在住房间的电表列表；
 * 选择电表后显示余额、电表状态，并可查询按月电费账单与每日用电明细（带柱状图）。
 * 完全复刻原版 DormElectricitySessionService 的匿名会话与页面数据解析。
 */
@Entry
@Component
struct DormElectricityPage {
  @State weishui: ElectricBuilding[] = [];
  @State floors: ElectricFloor[] = [];
  @State rooms: ElectricRoom[] = [];
  @State pickerLevel: number = 0; // 0 关闭，1 选楼栋，2 选楼层，3 选房间
  @State selBuildingId: string = '';
  @State selBuildingName: string = '';
  @State selFloorId: string = '';
  @State selFloorName: string = '';
  @State selRoomId: string = '';
  @State selRoomName: string = '';
  @State buildingInfo: string = '';

  @State meters: ElectricMeter[] = [];
  @State selectedMeter: string = '';
  @State hasBalance: boolean = false;
  @State vYffye: string = '';
  @State vBzdye: string = '';
  @State vZye: string = '';
  @State vZydl: string = '';
  @State vDbzt: string = '';
  @State vCbsj: string = '';
  @State vTypeName: string = '';

  @State panelMode: string = ''; // '' | 'bill' | 'daily'
  @State month: string = currentMonth();
  @State hasBill: boolean = false;
  @State billMonthText: string = '';
  @State billQcdl: string = '';
  @State billQmdl: string = '';
  @State billYdl: string = '';
  @State billYdje: string = '';
  @State dailyList: ElectricDaily[] = [];
  @State dailyMax: number = 1;
  @State dailyTotal: string = '';

  @State loading: boolean = false;
  @State loadingText: string = '';
  @State errorText: string = '';

  aboutToAppear(): void {
    this.loadCatalog();
  }

  private loadCatalog(): void {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const bytes = ctx.resourceManager.getRawFileContentSync('dorm_changan_tree.json');
      const text = util.TextDecoder.create('utf-8').decodeToString(bytes);
      const all = DormElectricityService.parseCatalog(text);
      const list: ElectricBuilding[] = [];
      for (const b of all) {
        if (b.group === '006') {
          list.push(b);
        }
      }
      this.weishui = list;
      hilog.info(0x0000, TAG, 'electric catalog weishui=%{public}d', list.length);
    } catch (e) {
      hilog.info(0x0000, TAG, 'electric catalog err %{public}s', JSON.stringify(e));
      this.errorText = '电费房间目录加载失败，请返回后重试。';
    }
  }

  private errorMessage(e: Object): string {
    if (e instanceof ElectricError) {
      if (e.code === 'empty') {
        return '该房间暂未查到电表，请核对房间或更换房间。';
      }
      if (e.code === 'session') {
        return '电费服务会话异常，请稍后重试。';
      }
      if (e.code === 'network') {
        return '电费服务暂时无法连接，请检查网络后重试。';
      }
      if (e.code === 'malformed') {
        return '电费服务返回异常，请稍后重试。';
      }
      return '电费服务返回异常，请稍后重试。';
    }
    return '查询失败，请稍后重试。';
  }

  private resetResult(): void {
    this.meters = [];
    this.selectedMeter = '';
    this.hasBalance = false;
    this.panelMode = '';
    this.hasBill = false;
    this.dailyList = [];
    this.dailyTotal = '';
    this.errorText = '';
  }

  private openPicker(level: number): void {
    this.errorText = '';
    if (level === 1) {
      this.pickerLevel = 1;
    } else if (level === 2 && this.selBuildingId.length > 0) {
      this.pickerLevel = 2;
    } else if (level === 3 && this.selFloorId.length > 0) {
      this.pickerLevel = 3;
    }
  }

  private chooseBuilding(b: ElectricBuilding): void {
    this.selBuildingId = b.id;
    this.selBuildingName = b.name;
    this.selFloorId = '';
    this.selFloorName = '';
    this.selRoomId = '';
    this.selRoomName = '';
    this.floors = b.floors;
    this.rooms = [];
    this.resetResult();
    this.pickerLevel = 2;
  }

  private chooseFloor(f: ElectricFloor): void {
    this.selFloorId = f.id;
    this.selFloorName = f.name;
    this.selRoomId = '';
    this.selRoomName = '';
    this.rooms = f.rooms;
    this.resetResult();
    this.pickerLevel = 3;
  }

  private chooseRoom(r: ElectricRoom): void {
    if (r.name.indexOf('充值前请确认') >= 0) {
      promptAction.showToast({ message: '该房间为占位项，请选择具体房间' });
      return;
    }
    this.selRoomId = r.id;
    this.selRoomName = r.name;
    this.buildingInfo = r.name;
    this.resetResult();
    this.pickerLevel = 0;
  }

  private pickerTitle(): string {
    if (this.pickerLevel === 1) {
      return '选择渭水校区楼栋';
    }
    if (this.pickerLevel === 2) {
      return `${this.selBuildingName} · 选择楼层`;
    }
    return `${this.selBuildingName} ${this.selFloorName} · 选择房间`;
  }

  private stepBack(): void {
    if (this.pickerLevel === 3) {
      this.pickerLevel = 2;
      return;
    }
    if (this.pickerLevel === 2) {
      this.pickerLevel = 1;
      return;
    }
    if (this.pickerLevel === 1) {
      this.pickerLevel = 0;
      return;
    }
    if (this.loading) {
      return;
    }
    router.back();
  }

  private async fetchMeters(): Promise<void> {
    if (this.selRoomId.length === 0) {
      promptAction.showToast({ message: '请先选择渭水宿舍房间' });
      this.pickerLevel = 1;
      return;
    }
    this.errorText = '';
    this.loading = true;
    this.loadingText = '正在绑定房间并查询电表…';
    this.meters = [];
    this.selectedMeter = '';
    this.hasBalance = false;
    this.panelMode = '';
    try {
      const list = await DormElectricityService.resolveRoom(this.selRoomId, this.buildingInfo);
      this.meters = list;
      if (list.length === 0) {
        this.errorText = '该房间暂未查到电表，请核对房间或更换房间。';
      } else if (list.length === 1) {
        await this.fetchBalance(list[0].comAddress);
      } else {
        promptAction.showToast({ message: `查到 ${list.length} 个电表，请选择` });
      }
    } catch (e) {
      this.errorText = this.errorMessage(e as Object);
    } finally {
      this.loading = false;
    }
  }

  private async fetchBalance(meter: string): Promise<void> {
    this.errorText = '';
    this.selectedMeter = meter;
    this.loading = true;
    this.loadingText = '正在读取电表余额…';
    this.hasBalance = false;
    this.panelMode = '';
    try {
      const b: ElectricBalance = await DormElectricityService.queryBalance(meter);
      this.vYffye = b.yffye;
      this.vBzdye = b.bzdye;
      this.vZye = b.zye;
      this.vZydl = b.zydl;
      this.vDbzt = b.dbzt;
      this.vCbsj = b.cbsj;
      this.vTypeName = b.typeName;
      this.hasBalance = true;
      this.month = currentMonth();
      this.hasBill = false;
      this.dailyList = [];
      this.dailyTotal = '';
    } catch (e) {
      this.errorText = this.errorMessage(e as Object);
    } finally {
      this.loading = false;
    }
  }

  private async queryBillMonth(): Promise<void> {
    if (this.selectedMeter.length === 0) {
      return;
    }
    this.errorText = '';
    this.loading = true;
    this.loadingText = '正在查询电费账单…';
    try {
      const b: ElectricBill = await DormElectricityService.queryBill(this.selectedMeter, this.month);
      this.billMonthText = b.month;
      this.billQcdl = b.qcdl;
      this.billQmdl = b.qmdl;
      this.billYdl = b.ydl;
      this.billYdje = b.ydje;
      this.hasBill = true;
    } catch (e) {
      this.hasBill = false;
      this.errorText = this.errorMessage(e as Object);
    } finally {
      this.loading = false;
    }
  }

  private async queryDailyMonth(): Promise<void> {
    if (this.selectedMeter.length === 0) {
      return;
    }
    this.errorText = '';
    this.loading = true;
    this.loadingText = '正在查询每日用电明细…';
    try {
      const list = await DormElectricityService.queryDaily(this.selectedMeter, this.month);
      let max = 0.0001;
      let total = 0;
      for (const item of list) {
        const v = Number(item.ydl);
        if (!isNaN(v)) {
          if (v > max) {
            max = v;
          }
          total += v;
        }
      }
      this.dailyMax = max;
      this.dailyList = list;
      this.dailyTotal = total.toFixed(2);
      if (list.length === 0) {
        promptAction.showToast({ message: '该月份暂无每日明细' });
      }
    } catch (e) {
      this.dailyList = [];
      this.errorText = this.errorMessage(e as Object);
    } finally {
      this.loading = false;
    }
  }

  private barHeight(ydl: string): number {
    const v = Number(ydl);
    if (isNaN(v) || v <= 0) {
      return 2;
    }
    const h = v / this.dailyMax * 86;
    return h < 2 ? 2 : h;
  }

  private dayShort(day: string): string {
    if (day.length >= 2 && day.charAt(day.length - 1) === '日') {
      return day.substring(0, day.length - 1);
    }
    return day;
  }

  private statusWarn(): boolean {
    return this.vDbzt.indexOf('报警') >= 0 || this.vDbzt.indexOf('欠费') >= 0 || this.vDbzt.indexOf('断') >= 0;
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
          this.stepBack();
        })
      Text('宿舍电费')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppColor.text)
      Blank()
      Text('刷新')
        .fontSize(14)
        .fontColor(AppColor.seed)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .onClick(() => {
          if (this.selRoomId.length > 0) {
            this.fetchMeters();
          } else {
            this.promptSelectRoom();
          }
        })
    }
    .width('100%')
    .padding({ left: 6, right: 12, top: 6, bottom: 6 })
    .backgroundColor(AppColor.bg)
  }

  private promptSelectRoom(): void {
    promptAction.showToast({ message: '请先选择渭水宿舍房间' });
    this.pickerLevel = 1;
  }

  @Builder
  private pickerView() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(28)
          .fontColor(AppColor.text)
          .width(36)
          .height(40)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.stepBack();
          })
        Text(this.pickerTitle())
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 8, right: 16, top: 6, bottom: 6 })
      .backgroundColor(AppColor.bg)

      List({ space: 8 }) {
        if (this.pickerLevel === 1) {
          ForEach(this.weishui, (b: ElectricBuilding) => {
            ListItem() {
              Row() {
                Text(b.name)
                  .fontSize(15)
                  .fontColor(AppColor.text)
                  .layoutWeight(1)
                if (b.id === this.selBuildingId) {
                  Text('已选')
                    .fontSize(12)
                    .fontColor(AppColor.seed)
                } else {
                  Text('›')
                    .fontSize(22)
                    .fontColor(AppColor.textSecondary)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .backgroundColor(AppColor.card)
              .borderRadius(12)
              .onClick(() => {
                this.chooseBuilding(b);
              })
            }
          }, (b: ElectricBuilding) => b.id)
        } else if (this.pickerLevel === 2) {
          ForEach(this.floors, (f: ElectricFloor) => {
            ListItem() {
              Row() {
                Text(f.name)
                  .fontSize(15)
                  .fontColor(AppColor.text)
                  .layoutWeight(1)
                if (f.id === this.selFloorId) {
                  Text('已选')
                    .fontSize(12)
                    .fontColor(AppColor.seed)
                } else {
                  Text('›')
                    .fontSize(22)
                    .fontColor(AppColor.textSecondary)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .backgroundColor(AppColor.card)
              .borderRadius(12)
              .onClick(() => {
                this.chooseFloor(f);
              })
            }
          }, (f: ElectricFloor) => f.id)
        } else {
          ForEach(this.rooms, (r: ElectricRoom) => {
            ListItem() {
              Row() {
                Text(r.name)
                  .fontSize(15)
                  .fontColor(r.name.indexOf('充值前请确认') >= 0 ? AppColor.textSecondary : AppColor.text)
                  .layoutWeight(1)
                if (r.id === this.selRoomId) {
                  Text('已选')
                    .fontSize(12)
                    .fontColor(AppColor.seed)
                } else {
                  Text('›')
                    .fontSize(22)
                    .fontColor(AppColor.textSecondary)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .backgroundColor(AppColor.card)
              .borderRadius(12)
              .onClick(() => {
                this.chooseRoom(r);
              })
            }
          }, (r: ElectricRoom) => r.id)
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, top: 10, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }

  @Builder
  private roomCard() {
    Column({ space: 12 }) {
      Row() {
        Text('渭水宿舍房间')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
        Blank()
        Text('仅渭水校区')
          .fontSize(11)
          .fontColor(AppColor.seed)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(AppColor.brandLight)
          .borderRadius(10)
      }
      .width('100%')

      if (this.selRoomId.length === 0) {
        Text('先选择楼栋、楼层和房间，再查询该房间电表')
          .fontSize(13)
          .fontColor(AppColor.textSecondary)
          .width('100%')
        Button('选择渭水宿舍房间')
          .fontSize(14)
          .height(42)
          .width('100%')
          .backgroundColor(AppColor.seed)
          .fontColor(Color.White)
          .onClick(() => {
            this.openPicker(1);
          })
      } else {
        Column({ space: 8 }) {
          Row() {
            Text(this.selBuildingName)
              .fontSize(14)
              .fontColor(AppColor.text)
              .layoutWeight(1)
            Text(this.selFloorName)
              .fontSize(14)
              .fontColor(AppColor.text)
              .width(80)
            Text('›')
              .fontSize(20)
              .fontColor(AppColor.textSecondary)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .backgroundColor(AppColor.bg)
          .borderRadius(10)
          .onClick(() => {
            this.openPicker(1);
          })
          Text(this.selRoomName)
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
            .width('100%')
          Row({ space: 10 }) {
            Button('更换房间')
              .fontSize(14)
              .height(40)
              .layoutWeight(1)
              .backgroundColor(AppColor.brandLight)
              .fontColor(AppColor.seed)
              .onClick(() => {
                this.openPicker(1);
              })
            Button('查询电表')
              .fontSize(14)
              .height(40)
              .layoutWeight(1)
              .backgroundColor(AppColor.seed)
              .fontColor(Color.White)
              .onClick(() => {
                this.fetchMeters();
              })
          }
          .width('100%')
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }

  @Builder
  private meterCard() {
    Column({ space: 10 }) {
      Text(`该房间查到 ${this.meters.length} 个电表`)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width('100%')
      ForEach(this.meters, (m: ElectricMeter) => {
        Row() {
          Column({ space: 4 }) {
            Text(m.pipLineName.length > 0 ? m.pipLineName : `${m.energyTypeName}表`)
              .fontSize(14)
              .fontWeight(m.comAddress === this.selectedMeter ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(AppColor.text)
              .width('100%')
            Text(`${m.energyTypeName}表 · 表号 ${m.comAddress}`)
              .fontSize(12)
              .fontColor(AppColor.textSecondary)
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          if (m.comAddress === this.selectedMeter) {
            Text('当前')
              .fontSize(12)
              .fontColor(AppColor.seed)
          } else {
            Text('查询 ›')
              .fontSize(13)
              .fontColor(AppColor.seed)
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor(m.comAddress === this.selectedMeter ? AppColor.brandLight : AppColor.bg)
        .borderRadius(10)
        .onClick(() => {
          this.fetchBalance(m.comAddress);
        })
      }, (m: ElectricMeter) => m.comAddress)
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }

  @Builder
  private balanceCard() {
    Column({ space: 14 }) {
      Row() {
        Column({ space: 4 }) {
          Text('总余额（元）')
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
          Text(this.vZye.length > 0 ? this.vZye : '--')
            .fontSize(34)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.statusWarn() ? '#D97706' : AppColor.seed)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Column({ space: 4 }) {
          Text(this.vTypeName.length > 0 ? this.vTypeName : '电能表')
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
          Text(this.vDbzt.length > 0 ? this.vDbzt : '--')
            .fontSize(12)
            .fontColor(this.statusWarn() ? '#D97706' : '#2E9E6B')
            .textAlign(TextAlign.End)
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')

      Column({ space: 8 }) {
        Row() {
          Text('预付费余额')
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
            .layoutWeight(1)
          Text(`${this.vYffye.length > 0 ? this.vYffye : '--'} 元`)
            .fontSize(14)
            .fontColor(AppColor.text)
        }
        .width('100%')
        Row() {
          Text('补助电余额')
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
            .layoutWeight(1)
          Text(`${this.vBzdye.length > 0 ? this.vBzdye : '--'} 元`)
            .fontSize(14)
            .fontColor(AppColor.text)
        }
        .width('100%')
        Row() {
          Text('总用电量')
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
            .layoutWeight(1)
          Text(`${this.vZydl.length > 0 ? this.vZydl : '--'} kWh`)
            .fontSize(14)
            .fontColor(AppColor.text)
        }
        .width('100%')
        Row() {
          Text('数据时间')
            .fontSize(13)
            .fontColor(AppColor.textSecondary)
            .layoutWeight(1)
          Text(this.vCbsj.length > 0 ? this.vCbsj : '--')
            .fontSize(13)
            .fontColor(AppColor.text)
        }
        .width('100%')
      }
      .width('100%')
      .padding(12)
      .backgroundColor(AppColor.bg)
      .borderRadius(12)

      Row({ space: 10 }) {
        Button('电费账单')
          .fontSize(14)
          .height(38)
          .layoutWeight(1)
          .backgroundColor(this.panelMode === 'bill' ? AppColor.seed : AppColor.brandLight)
          .fontColor(this.panelMode === 'bill' ? Color.White : AppColor.seed)
          .onClick(() => {
            this.panelMode = 'bill';
            this.hasBill = false;
            this.queryBillMonth();
          })
        Button('用电明细')
          .fontSize(14)
          .height(38)
          .layoutWeight(1)
          .backgroundColor(this.panelMode === 'daily' ? AppColor.seed : AppColor.brandLight)
          .fontColor(this.panelMode === 'daily' ? Color.White : AppColor.seed)
          .onClick(() => {
            this.panelMode = 'daily';
            this.dailyList = [];
            this.queryDailyMonth();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }

  @Builder
  private monthBar() {
    Row({ space: 10 }) {
      Button('‹')
        .fontSize(18)
        .height(34)
        .width(44)
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .onClick(() => {
          this.month = shiftMonth(this.month, -1);
          if (this.panelMode === 'bill') {
            this.hasBill = false;
            this.queryBillMonth();
          } else {
            this.dailyList = [];
            this.queryDailyMonth();
          }
        })
      Text(this.month)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Button('›')
        .fontSize(18)
        .height(34)
        .width(44)
        .backgroundColor(AppColor.brandLight)
        .fontColor(AppColor.seed)
        .onClick(() => {
          const next = shiftMonth(this.month, 1);
          if (next > currentMonth()) {
            promptAction.showToast({ message: '不能查询未来月份' });
            return;
          }
          this.month = next;
          if (this.panelMode === 'bill') {
            this.hasBill = false;
            this.queryBillMonth();
          } else {
            this.dailyList = [];
            this.queryDailyMonth();
          }
        })
    }
    .width('100%')
  }

  @Builder
  private billCard() {
    Column({ space: 10 }) {
      Text(`电费账单 · ${this.billMonthText.length > 0 ? this.billMonthText : this.month}`)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width('100%')
      this.monthBar()
      if (this.hasBill) {
        Column({ space: 8 }) {
          Row() {
            Text('期初读数')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .layoutWeight(1)
            Text(this.billQcdl.length > 0 ? this.billQcdl : '--')
              .fontSize(14)
              .fontColor(AppColor.text)
          }
          .width('100%')
          Row() {
            Text('期末读数')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .layoutWeight(1)
            Text(this.billQmdl.length > 0 ? this.billQmdl : '--')
              .fontSize(14)
              .fontColor(AppColor.text)
          }
          .width('100%')
          Row() {
            Text('本月用电量')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .layoutWeight(1)
            Text(`${this.billYdl.length > 0 ? this.billYdl : '--'} kWh`)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
          }
          .width('100%')
          Row() {
            Text('本月电费')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
              .layoutWeight(1)
            Text(`${this.billYdje.length > 0 ? this.billYdje : '--'} 元`)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.seed)
          }
          .width('100%')
        }
        .width('100%')
        .padding(12)
        .backgroundColor(AppColor.bg)
        .borderRadius(12)
      } else {
        Text('切换月份可重新查询账单')
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }

  @Builder
  private dailyCard() {
    Column({ space: 10 }) {
      Row() {
        Text(`用电明细 · ${this.month}`)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .layoutWeight(1)
        if (this.dailyList.length > 0) {
          Text(`合计 ${this.dailyTotal} kWh`)
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
        }
      }
      .width('100%')
      this.monthBar()
      if (this.dailyList.length > 0) {
        Row() {
          ForEach(this.dailyList, (d: ElectricDaily, index: number) => {
            Column() {
              Blank()
              Row()
                .width('68%')
                .height(this.barHeight(d.ydl))
                .backgroundColor('#1F8A70')
                .borderRadius(2)
              Text((index + 1) % 5 === 1 ? this.dayShort(d.day) : '')
                .fontSize(8)
                .fontColor(AppColor.textSecondary)
                .height(12)
            }
            .layoutWeight(1)
            .height(104)
            .justifyContent(FlexAlign.End)
            .alignItems(HorizontalAlign.Center)
          }, (d: ElectricDaily) => d.day)
        }
        .width('100%')
        .height(112)
        .padding({ left: 4, right: 4, top: 4 })
        .backgroundColor(AppColor.bg)
        .borderRadius(10)
        .alignItems(VerticalAlign.Bottom)

        Column({ space: 6 }) {
          ForEach(this.dailyList, (d: ElectricDaily) => {
            Row() {
              Text(d.day)
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
                .width(46)
              Text(`${d.ydl} kWh`)
                .fontSize(12)
                .fontColor(AppColor.text)
                .layoutWeight(1)
              Text(`${d.ydje} 元`)
                .fontSize(12)
                .fontColor(AppColor.textSecondary)
            }
            .width('100%')
            .padding({ top: 4, bottom: 4 })
          }, (d: ElectricDaily) => d.day)
        }
        .width('100%')
      } else {
        Text('选择月份后将加载每日用电柱状图与明细')
          .fontSize(12)
          .fontColor(AppColor.textSecondary)
          .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(18)
  }

  @Builder
  private loadingOverlay() {
    Column({ space: 12 }) {
      LoadingProgress()
        .width(32)
        .height(32)
        .color(AppColor.seed)
      Text(this.loadingText)
        .fontSize(13)
        .fontColor(AppColor.textSecondary)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('rgba(245,247,250,0.86)')
  }

  build() {
    Column() {
      this.headerBar()
      if (this.pickerLevel > 0) {
        this.pickerView()
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          Scroll() {
            Column({ space: 14 }) {
              this.roomCard()

              if (this.errorText.length > 0) {
                Row({ space: 8 }) {
                  Text('⚠')
                    .fontSize(16)
                    .fontColor(AppColor.warning)
                  Text(this.errorText)
                    .fontSize(13)
                    .fontColor('#B45309')
                    .lineHeight(19)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding(12)
                .backgroundColor('#FEF3C7')
                .borderRadius(12)
              }

              if (this.meters.length > 0) {
                this.meterCard()
              }
              if (this.hasBalance) {
                this.balanceCard()
              }
              if (this.hasBalance && this.panelMode === 'bill') {
                this.billCard()
              }
              if (this.hasBalance && this.panelMode === 'daily') {
                this.dailyCard()
              }

              Text('电费数据来自第三方电费查询服务，仅供参考，请以学校后勤收费系统为准。')
                .fontSize(11)
                .fontColor(AppColor.textSecondary)
                .lineHeight(17)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ left: 8, right: 8, top: 4, bottom: 20 })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12 })
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .align(Alignment.TopStart)

          if (this.loading) {
            this.loadingOverlay()
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}