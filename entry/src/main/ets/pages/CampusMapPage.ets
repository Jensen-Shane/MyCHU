import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { AsyncCallback, BusinessError } from '@kit.BasicServicesKit';
import { geoLocationManager } from '@kit.LocationKit';
import { map, mapCommon, MapComponent } from '@kit.MapKit';
import { promptAction, router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor, AppTheme } from '../common/Theme';
import {
  CampusLabel,
  CampusMapService,
  CampusPlace,
  IndoorFeature,
  IndoorManifest,
  MapCoordinate
} from '../services/CampusMapService';

const TAG: string = 'MyCHU';
const CAMPUS_INIT_ZOOM: number = 16.55;
const CAMPUS_MIN_ZOOM: number = 16.5;
const CAMPUS_MAX_ZOOM: number = 19;
// 初始 16.55 比例尺下整屏对应的半宽/半高（WGS84 度）；比例尺变大时按 2^(init-zoom) 缩小。
const CAMPUS_VIEW_HALF_LON: number = 0.00291;
const CAMPUS_VIEW_HALF_LAT: number = 0.00563;
const CAMPUS_CENTER_CLAMP_ZOOM: number = 16.8;
const CAMPUS_FOCUS_ZOOM: number = 17.5;
const MAP_PIN_ROOM: string = 'maps/map_pin_room.png';
const MAP_PIN_ACTIVE: string = 'maps/map_pin_active.png';

interface LabelBox {
  x1: number;
  y1: number;
  x2: number;
  y2: number;
}

interface ScreenPoint {
  x: number;
  y: number;
}

interface CampusBand {
  mid: number;
  half: number;
  valid: boolean;
}

/** 渭水校区地图：室外内嵌花瓣地图（镜头限制在校区及周边范围，支持定位），室内保留自绘楼层图。 */
@Component
export struct CampusMapView {
  @Prop showBack: boolean = false;
  @Prop initialFocus: string = '';
  @StorageLink('appearanceRevision') @Watch('onAppearanceChanged') appearanceRevision: number = 0;

  @State viewW: number = 0;
  @State viewH: number = 0;
  @State mode: string = 'outdoor';

  @State hasSelection: boolean = false;
  @State selectedName: string = '';
  @State selectedCategory: string = '';
  @State selectedCoordText: string = '';
  @State selectedIndoorKey: string = '';
  @State selectedVerified: boolean = false;

  @State indoorName: string = '';
  @State indoorKey: string = '';
  @State indoorFloor: number = 1;
  @State indoorFloors: number[] = [];
  @State hasIndoorSelection: boolean = false;
  @State indoorSelectedTitle: string = '';
  @State indoorSelectedSub: string = '';

  @State query: string = '';
  @State searchResults: CampusPlace[] = [];
  @State showResults: boolean = false;

  @State mapReady: boolean = false;
  @State mapError: string = '';
  @State locating: boolean = false;
  @State offlineMap: boolean = false;
  private hasUserLocation: boolean = false;
  private userGcjLon: number = 0;
  private userGcjLat: number = 0;
  private outdoorCamLon: number = 0;
  private outdoorCamLat: number = 0;
  private outdoorPpm: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private abilityContext: common.UIAbilityContext | null = null;

  private mapOptions: mapCommon.MapOptions = {
    position: {
      target: { latitude: 34.3716, longitude: 108.8975 },
      zoom: CAMPUS_INIT_ZOOM
    },
    minZoom: CAMPUS_MIN_ZOOM,
    maxZoom: CAMPUS_MAX_ZOOM,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    zoomControlsEnabled: false,
    myLocationControlsEnabled: false,
    compassControlsEnabled: false,
    scaleControlsEnabled: false,
    dayNightMode: AppTheme.isDark ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.DAY
  };
  private mapCallback: AsyncCallback<map.MapComponentController> =
    (err: BusinessError, controller: map.MapComponentController): void => {
      this.handleMapReady(err, controller);
    };
  private mapController: map.MapComponentController | null = null;
  private mapEventManager: map.MapEventManager | null = null;
  private mapMarkersReady: boolean = false;
  private campusCenterGcj: mapCommon.LatLng = { latitude: 34.3716, longitude: 108.8975 };
  private campusBoundsGcj: mapCommon.LatLngBounds | null = null;
  private gcjLonOffset: number = 0;
  private gcjLatOffset: number = 0;
  private indoorMarkers: Map<string, map.Marker> = new Map<string, map.Marker>();
  private markerPlaceIds: Map<string, string> = new Map<string, string>();
  private selectedMarker: map.Marker | null = null;
  private selectionSeq: number = 0;
  private lastMarkerClickAt: number = 0;
  private locationGranted: boolean = false;
  private mapTimeoutId: number = -1;

  private boundary: MapCoordinate[] = [];
  private places: CampusPlace[] = [];
  private labels: CampusLabel[] = [];
  private sortedLabels: CampusLabel[] = [];
  private manifests: IndoorManifest[] = [];
  private indoorBuildingNames: string[] = [];
  private features: IndoorFeature[] = [];
  private indoorCache: Map<string, IndoorFeature[]> = new Map<string, IndoorFeature[]>();

  private dataLoaded: boolean = false;
  private canvasReady: boolean = false;
  private cameraInitialized: boolean = false;
  private pendingFocusText: string = '';

  private minLon: number = 108.8851438;
  private maxLon: number = 108.9099449;
  private minLat: number = 34.3653785;
  private maxLat: number = 34.3778623;

  private camLon: number = 108.8975;
  private camLat: number = 34.3716;
  private ppm: number = 0.17;
  private minPpm: number = 0.08;
  private maxPpm: number = 5.0;

  private savedCamLon: number = 108.8975;
  private savedCamLat: number = 34.3716;
  private savedPpm: number = 0.17;

  private panStartLon: number = 108.8975;
  private panStartLat: number = 34.3716;
  private pinchStartPpm: number = 0.17;

  private selectedPlaceRef: CampusPlace | null = null;
  private selectedFeatureRef: IndoorFeature | null = null;

  private readonly mPerLon: number = 91888;
  private readonly mPerLat: number = 110860;

  aboutToAppear(): void {
    this.abilityContext = getContext(this) as common.UIAbilityContext;
    try {
      this.boundary = CampusMapService.loadWeishuiBoundary(this.abilityContext);
      const allPlaces = CampusMapService.loadWeishuiPlaces(this.abilityContext);
      const insidePlaces: CampusPlace[] = [];
      for (const p of allPlaces) {
        if (this.pointInBoundary(p.display.lon, p.display.lat)) {
          insidePlaces.push(p);
        }
      }
      this.places = insidePlaces;
      this.labels = CampusMapService.loadWeishuiLabels(this.abilityContext);
      this.manifests = CampusMapService.loadIndoorManifests(this.abilityContext);
      this.sortedLabels = this.labels.slice();
      this.sortedLabels.sort((a: CampusLabel, b: CampusLabel): number => b.priority - a.priority);
      const names: string[] = [];
      for (const m of this.manifests) {
        names.push(m.displayName);
      }
      this.indoorBuildingNames = names;
      this.measureBoundary();
      this.dataLoaded = true;
      if (this.initialFocus.length > 0) {
        this.pendingFocusText = this.initialFocus;
      }
      hilog.info(0x0000, TAG, 'map data loaded places=%{public}d labels=%{public}d indoor=%{public}d',
        this.places.length, this.labels.length, this.manifests.length);
    } catch (e) {
      hilog.info(0x0000, TAG, 'map data error %{public}s', JSON.stringify(e));
    }
    this.startMapTimeout();
  }

  /** 12 秒内花瓣地图没回调就切到本地离线校区底图，保证地图页始终可用；用户也可点“重试花瓣”。 */
  private startMapTimeout(): void {
    if (this.mapTimeoutId !== -1) {
      clearTimeout(this.mapTimeoutId);
    }
    this.mapTimeoutId = setTimeout((): void => {
      this.mapTimeoutId = -1;
      if (!this.mapReady && !this.offlineMap) {
        hilog.error(0x0000, TAG, 'petal map init timeout, fallback to offline canvas');
        this.enterOfflineMap('花瓣地图加载超时');
      }
    }, 12000);
  }

  /** 花瓣地图不可用时退回本地 Canvas 校区底图：边界、楼宇、地点、4 栋室内图与定位都还能用。 */
  private enterOfflineMap(reason: string): void {
    this.mapError = reason;
    this.offlineMap = true;
    this.mapReady = false;
    this.mapController = null;
    this.mapEventManager = null;
    this.mapMarkersReady = false;
    this.indoorMarkers.clear();
    this.selectedMarker = null;
    this.fitOutdoorCamera();
    this.cameraInitialized = true;
    if (this.mode === 'indoor') {
      this.fitIndoorCameraByKey(this.indoorKey);
    }
    setTimeout(() => {
      this.redraw();
    }, 60);
  }

  private fitIndoorCameraByKey(key: string): void {
    for (const m of this.manifests) {
      if (m.key === key) {
        this.fitIndoorCamera(m);
        return;
      }
    }
  }

  private retryPetalMap(): void {
    if (this.mapTimeoutId !== -1) {
      clearTimeout(this.mapTimeoutId);
      this.mapTimeoutId = -1;
    }
    this.offlineMap = false;
    this.mapError = '';
    this.mapReady = false;
    this.mapController = null;
    this.mapEventManager = null;
    this.mapMarkersReady = false;
    this.indoorMarkers.clear();
    this.selectedMarker = null;
    this.cameraInitialized = false;
    this.startMapTimeout();
    hilog.info(0x0000, TAG, 'petal map retry from offline fallback');
  }

  aboutToDisappear(): void {
    if (this.mapTimeoutId !== -1) {
      clearTimeout(this.mapTimeoutId);
      this.mapTimeoutId = -1;
    }
  }

  onBackPress(): boolean {
    if (this.mode === 'indoor') {
      this.exitIndoor();
      return true;
    }
    return false;
  }

  private measureBoundary(): void {
    if (this.boundary.length < 3) {
      return;
    }
    let minLon = this.boundary[0].lon;
    let maxLon = this.boundary[0].lon;
    let minLat = this.boundary[0].lat;
    let maxLat = this.boundary[0].lat;
    for (const p of this.boundary) {
      if (p.lon < minLon) { minLon = p.lon; }
      if (p.lon > maxLon) { maxLon = p.lon; }
      if (p.lat < minLat) { minLat = p.lat; }
      if (p.lat > maxLat) { maxLat = p.lat; }
    }
    this.minLon = minLon;
    this.maxLon = maxLon;
    this.minLat = minLat;
    this.maxLat = maxLat;
  }

  private toGcj02(lon: number, lat: number): mapCommon.LatLng {
    const wgs: mapCommon.LatLng = { latitude: lat, longitude: lon };
    try {
      return map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, wgs);
    } catch (e) {
      return { latitude: lat, longitude: lon };
    }
  }

  /** 预先转换校区中心、边界与受限相机范围（WGS84 → GCJ02），地图只在校区这一小块区域内活动。 */
  private prepareCampusMap(): void {
    const centerLon = (this.minLon + this.maxLon) / 2;
    const centerLat = (this.minLat + this.maxLat) / 2;
    this.campusCenterGcj = this.toGcj02(centerLon, centerLat);
    this.gcjLonOffset = this.campusCenterGcj.longitude - centerLon;
    this.gcjLatOffset = this.campusCenterGcj.latitude - centerLat;
    // 镜头不能拖出校区外接框（不裁剪底图，只限制平移范围）。
    this.campusBoundsGcj = {
      southwest: this.toGcj02(this.minLon, this.minLat),
      northeast: this.toGcj02(this.maxLon, this.maxLat)
    };
    this.mapOptions = {
      position: {
        target: this.campusCenterGcj,
        zoom: CAMPUS_INIT_ZOOM
      },
      minZoom: CAMPUS_MIN_ZOOM,
      maxZoom: CAMPUS_MAX_ZOOM,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      zoomControlsEnabled: false,
      myLocationControlsEnabled: false,
      compassControlsEnabled: false,
      scaleControlsEnabled: false,
      dayNightMode: this.mapDayNightMode()
    };
  }

  private mapDayNightMode(): mapCommon.DayNightMode {
    return AppTheme.isDark ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.DAY;
  }

  /** 深浅外观切换时同步花瓣地图日夜模式（深色主题下底图也使用夜间配色）。 */
  onAppearanceChanged(): void {
    const controller = this.mapController;
    if (controller === null) {
      return;
    }
    try {
      controller.setDayNightMode(this.mapDayNightMode());
    } catch (e) {
      hilog.error(0x0000, TAG, 'setDayNightMode error %{public}s', JSON.stringify(e));
    }
  }

  private pointInBoundary(lon: number, lat: number): boolean {
    if (this.boundary.length < 3) {
      return true;
    }
    let inside = false;
    let j = this.boundary.length - 1;
    for (let i = 0; i < this.boundary.length; i++) {
      const xi = this.boundary[i].lon;
      const yi = this.boundary[i].lat;
      const xj = this.boundary[j].lon;
      const yj = this.boundary[j].lat;
      const intersect = ((yi > lat) !== (yj > lat)) && (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi);
      if (intersect) {
        inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  private bottomInset(): number {
    return this.showBack ? 22 : 100;
  }

  private topInset(): number {
    return 66;
  }

  private ensureCamera(): void {
    if (this.viewW <= 0 || this.viewH <= 0 || !this.dataLoaded) {
      return;
    }
    if (!this.cameraInitialized) {
      this.fitOutdoorCamera();
      this.cameraInitialized = true;
      this.applyPendingFocus();
      this.redraw();
      return;
    }
    this.redraw();
  }

  private fitOutdoorCamera(): void {
    const lonSpan = this.maxLon - this.minLon;
    const latSpan = this.maxLat - this.minLat;
    const worldW = lonSpan * this.mPerLon;
    const worldH = latSpan * this.mPerLat;
    const availW = Math.max(120, this.viewW - 36);
    const availH = Math.max(160, this.viewH - 220);
    if (worldW > 0 && worldH > 0) {
      this.ppm = Math.min(availW / worldW, availH / worldH);
    }
    this.camLon = (this.minLon + this.maxLon) / 2;
    this.camLat = (this.minLat + this.maxLat) / 2;
    this.minPpm = this.ppm * 0.72;
    this.maxPpm = 4.6;
  }

  private fitIndoorCamera(manifest: IndoorManifest): void {
    const b = manifest.bounds;
    const worldW = (b.east - b.west) * this.mPerLon;
    const worldH = (b.north - b.south) * this.mPerLat;
    const availW = Math.max(120, this.viewW - 36);
    const availH = Math.max(160, this.viewH - 245);
    if (worldW > 0 && worldH > 0) {
      this.ppm = Math.min(availW / worldW, availH / worldH);
    }
    this.camLon = (b.west + b.east) / 2;
    this.camLat = (b.south + b.north) / 2;
    this.minPpm = this.ppm * 0.7;
    this.maxPpm = this.ppm * 5.5;
  }

  private sx(lon: number): number {
    return this.viewW / 2 + (lon - this.camLon) * this.mPerLon * this.ppm;
  }

  private sy(lat: number): number {
    return this.viewH / 2 - (lat - this.camLat) * this.mPerLat * this.ppm;
  }

  private redraw(): void {
    if (!this.canvasReady || this.viewW <= 0 || this.viewH <= 0) {
      return;
    }
    if (this.mode === 'indoor') {
      const ctx = this.ctx;
      ctx.clearRect(0, 0, this.viewW, this.viewH);
      this.drawIndoor();
      return;
    }
    if (this.mode === 'outdoor' && this.offlineMap) {
      const ctx = this.ctx;
      ctx.clearRect(0, 0, this.viewW, this.viewH);
      this.drawOutdoor();
      this.drawUserLocationDot();
    }
  }

  private drawUserLocationDot(): void {
    if (!this.hasUserLocation) {
      return;
    }
    const x = this.sx(this.userGcjLon);
    const y = this.sy(this.userGcjLat);
    const ctx = this.ctx;
    ctx.beginPath();
    ctx.arc(x, y, 18, 0, Math.PI * 2);
    ctx.fillStyle = 'rgba(10,92,173,0.18)';
    ctx.fill();
    ctx.beginPath();
    ctx.arc(x, y, 8, 0, Math.PI * 2);
    ctx.fillStyle = '#0A5CAD';
    ctx.fill();
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = 2.5;
    ctx.stroke();
  }

  /** 本地 WGS-84 → GCJ-02 粗略转换，离线底图没有 Map Kit 时用于定位蓝点。 */
  private wgsToGcjLocal(lon: number, lat: number): MapCoordinate {
    const a = 6378245.0;
    const ee = 0.00669342162296594323;
    const x = lon - 105.0;
    const y = lat - 35.0;
    let dLat = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * Math.sqrt(Math.abs(x));
    dLat += (20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0 / 3.0;
    dLat += (20.0 * Math.sin(y * Math.PI) + 40.0 * Math.sin(y / 3.0 * Math.PI)) * 2.0 / 3.0;
    dLat += (160.0 * Math.sin(y / 12.0 * Math.PI) + 320.0 * Math.sin(y * Math.PI / 30.0)) * 2.0 / 3.0;
    let dLon = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * Math.sqrt(Math.abs(x));
    dLon += (20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0 / 3.0;
    dLon += (20.0 * Math.sin(x * Math.PI) + 40.0 * Math.sin(x / 3.0 * Math.PI)) * 2.0 / 3.0;
    dLon += (150.0 * Math.sin(x / 12.0 * Math.PI) + 300.0 * Math.sin(x / 30.0 * Math.PI)) * 2.0 / 3.0;
    const radLat = lat / 180.0 * Math.PI;
    let magic = Math.sin(radLat);
    magic = 1.0 - ee * magic * magic;
    const sqrtMagic = Math.sqrt(magic);
    dLat = (dLat * 180.0) / ((a * (1.0 - ee)) / (magic * sqrtMagic) * Math.PI);
    dLon = (dLon * 180.0) / (a / sqrtMagic * Math.cos(radLat) * Math.PI);
    return { lon: lon + dLon, lat: lat + dLat };
  }

  // ======================== 室外地图绘制 ========================

  private fillStrokePolygon(points: MapCoordinate[], fill: string, stroke: string, lineWidth: number): void {
    if (points.length < 3) {
      return;
    }
    const ctx = this.ctx;
    ctx.beginPath();
    for (let i = 0; i < points.length; i++) {
      const x = this.sx(points[i].lon);
      const y = this.sy(points[i].lat);
      if (i === 0) {
        ctx.moveTo(x, y);
      } else {
        ctx.lineTo(x, y);
      }
    }
    ctx.closePath();
    if (fill.length > 0) {
      ctx.fillStyle = fill;
      ctx.fill();
    }
    if (stroke.length > 0 && lineWidth > 0) {
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lineWidth;
      ctx.stroke();
    }
  }

  private strokePolyline(points: MapCoordinate[], stroke: string, lineWidth: number): void {
    if (points.length < 2) {
      return;
    }
    const ctx = this.ctx;
    ctx.beginPath();
    for (let i = 0; i < points.length; i++) {
      const x = this.sx(points[i].lon);
      const y = this.sy(points[i].lat);
      if (i === 0) {
        ctx.moveTo(x, y);
      } else {
        ctx.lineTo(x, y);
      }
    }
    ctx.strokeStyle = stroke;
    ctx.lineWidth = lineWidth;
    ctx.stroke();
  }

  private indoorKeyForPlace(placeId: string): string {
    for (const m of this.manifests) {
      if (m.buildingPlaceId === placeId) {
        return m.key;
      }
    }
    return '';
  }

  // ======================== 花瓣地图（室外） ========================

  private handleMapReady(err: BusinessError, controller: map.MapComponentController): void {
    if (this.mapTimeoutId !== -1) {
      clearTimeout(this.mapTimeoutId);
      this.mapTimeoutId = -1;
    }
    if (err) {
      hilog.error(0x0000, TAG, 'map ready error code=%{public}s msg=%{public}s',
        `${err.code}`, `${err.message}`);
      this.enterOfflineMap(`花瓣地图服务不可用（${err.code}）`);
      return;
    }
    this.mapController = controller;
    this.mapReady = true;
    this.mapError = '';
    try {
      // 坐标转换和遮罩依赖已初始化的 Map Kit，放在地图就绪后再准备。
      this.prepareCampusMap();
      hilog.info(0x0000, TAG, 'campus center gcj lon=%{public}f lat=%{public}f',
        this.campusCenterGcj.longitude, this.campusCenterGcj.latitude);
      controller.setMyLocationControlsEnabled(false);
      controller.setMinZoom(CAMPUS_MIN_ZOOM);
      controller.setMaxZoom(CAMPUS_MAX_ZOOM);
      controller.setDayNightMode(this.mapDayNightMode());
      if (this.campusBoundsGcj !== null) {
        controller.setLatLngBounds(this.campusBoundsGcj);
      }
      controller.moveCamera(map.newLatLng(this.campusCenterGcj, CAMPUS_INIT_ZOOM));
      // 首次加载时原生底图会用初始 mapOptions 覆盖第一帧镜头，稍后再校正一次，避免首屏停在默认偏移位置。
      setTimeout((): void => {
        if (this.mapReady && this.mapController !== null && this.pendingFocusText.length === 0) {
          try {
            this.mapController.moveCamera(map.newLatLng(this.campusCenterGcj, CAMPUS_INIT_ZOOM));
          } catch (e) {
            hilog.error(0x0000, TAG, 'delayed center error %{public}s', JSON.stringify(e));
          }
        }
      }, 450);
      const eventManager: map.MapEventManager = controller.getEventManager();
      this.mapEventManager = eventManager;
      eventManager.on('markerClick', (marker: map.Marker): void => {
        this.handleMarkerClick(marker);
      });
      eventManager.on('mapClick', (_latLng: mapCommon.LatLng): void => {
        this.handleMapTap();
      });
      // Map Kit 的双指捏合不会遵守 setMinZoom/setMaxZoom，手势结束后主动夹回比例尺范围。
      eventManager.on('cameraIdle', (): void => {
        this.clampCampusZoom();
      });
    } catch (e) {
      hilog.error(0x0000, TAG, 'map init handlers error %{public}s', JSON.stringify(e));
    }
    this.addIndoorMarkers(controller);
    this.requestLocationPermissions(false);
    if (this.pendingFocusText.length > 0) {
      this.applyPendingFocus();
    }
    hilog.info(0x0000, TAG, 'petal map ready');
  }

  /** 捏合手势不受 MapOptions.minZoom/maxZoom 约束时，在地图静止后把比例尺和镜头拉回校区范围。 */
  private halfViewLonAt(zoom: number): number {
    return CAMPUS_VIEW_HALF_LON * Math.pow(2, CAMPUS_INIT_ZOOM - zoom);
  }

  private halfViewLatAt(zoom: number): number {
    return CAMPUS_VIEW_HALF_LAT * Math.pow(2, CAMPUS_INIT_ZOOM - zoom);
  }

  /** 指定经度处校区边界多边形的南北跨度（WGS84）。 */
  private verticalCampusBand(lon: number): CampusBand {
    let low = 1e9;
    let high = -1e9;
    let hits = 0;
    const n = this.boundary.length;
    for (let i = 0; i < n; i++) {
      const a = this.boundary[i];
      const b = this.boundary[(i + 1) % n];
      if (Math.abs(b.lon - a.lon) < 1e-9) {
        continue;
      }
      const minX = Math.min(a.lon, b.lon);
      const maxX = Math.max(a.lon, b.lon);
      if (lon < minX || lon > maxX) {
        continue;
      }
      const t = (lon - a.lon) / (b.lon - a.lon);
      if (t < 0 || t > 1) {
        continue;
      }
      const y = a.lat + t * (b.lat - a.lat);
      if (y < low) {
        low = y;
      }
      if (y > high) {
        high = y;
      }
      hits++;
    }
    if (hits < 2) {
      return { mid: 0, half: 0, valid: false };
    }
    return { mid: (low + high) / 2, half: (high - low) / 2, valid: true };
  }

  /** 捏合手势不受 MapOptions.minZoom/maxZoom 约束时，在地图静止后把比例尺和镜头拉回校区范围。 */
  private clampCampusZoom(): void {
    const controller = this.mapController;
    if (controller === null || !this.mapReady) {
      return;
    }
    try {
      const camera: mapCommon.CameraPosition = controller.getCameraPosition();
      let zoom = camera.zoom;
      let target: mapCommon.LatLng = camera.target;
      let changed = false;
      if (zoom < CAMPUS_MIN_ZOOM - 0.02) {
        zoom = CAMPUS_MIN_ZOOM;
        changed = true;
      } else if (zoom > CAMPUS_MAX_ZOOM + 0.02) {
        zoom = CAMPUS_MAX_ZOOM;
        changed = true;
      }
      // 全景比例尺下：镜头中心沿校区带状多边形居中，不靠外接矩形四角，避免拖到东侧还露出大片铁路/空地。
      if (zoom <= CAMPUS_CENTER_CLAMP_ZOOM && this.boundary.length >= 3) {
        const wgsLon = target.longitude - this.gcjLonOffset;
        const wgsLat = target.latitude - this.gcjLatOffset;
        const halfW = this.halfViewLonAt(zoom);
        if (this.maxLon - this.minLon > halfW * 2) {
          const clampedLon = Math.max(this.minLon + halfW, Math.min(this.maxLon - halfW, wgsLon));
          const band = this.verticalCampusBand(clampedLon);
          if (band.valid) {
            const halfH = this.halfViewLatAt(zoom);
            const slack = Math.max(0, band.half - halfH * 0.95);
            const clampedLat = Math.max(band.mid - slack, Math.min(band.mid + slack, wgsLat));
            const gcjTarget = this.toGcj02(clampedLon, clampedLat);
            if (Math.abs(gcjTarget.longitude - target.longitude) > 1e-6 ||
              Math.abs(gcjTarget.latitude - target.latitude) > 1e-6) {
              target = gcjTarget;
              changed = true;
            }
          }
        }
      }
      if (changed) {
        controller.animateCamera(map.newLatLng(target, zoom), 180);
      }
    } catch (e) {
      hilog.error(0x0000, TAG, 'clamp zoom error %{public}s', JSON.stringify(e));
    }
  }

  private findPlaceById(placeId: string): CampusPlace | null {
    for (const p of this.places) {
      if (p.placeId === placeId) {
        return p;
      }
    }
    return null;
  }

  /** 只给四栋有室内图的楼各放一枚“室”标，其余地点靠搜索定位，保持底图干净轻量。 */
  private async addIndoorMarkers(controller: map.MapComponentController): Promise<void> {
    if (this.mapMarkersReady) {
      return;
    }
    this.mapMarkersReady = true;
    for (const m of this.manifests) {
      const place = this.findPlaceById(m.buildingPlaceId);
      if (place === null) {
        continue;
      }
      const options: mapCommon.MarkerOptions = {
        position: this.toGcj02(place.display.lon, place.display.lat),
        title: m.displayName,
        icon: MAP_PIN_ROOM,
        anchorU: 0.5,
        anchorV: 0.92,
        clickable: true,
        zIndex: 5
      };
      try {
        const marker: map.Marker = await controller.addMarker(options);
        this.indoorMarkers.set(place.placeId, marker);
        this.markerPlaceIds.set(marker.getId(), place.placeId);
      } catch (e) {
        hilog.error(0x0000, TAG, 'add indoor marker error key=%{public}s err=%{public}s',
          m.key, JSON.stringify(e));
      }
    }
  }

  private handleMarkerClick(marker: map.Marker): void {
    this.lastMarkerClickAt = Date.now();
    const placeId = this.markerPlaceIds.get(marker.getId());
    if (placeId === undefined) {
      return;
    }
    const place = this.findPlaceById(placeId);
    if (place !== null) {
      this.selectPlace(place, false);
    }
  }

  private handleMapTap(): void {
    if (Date.now() - this.lastMarkerClickAt < 350) {
      return;
    }
    if (this.hasSelection) {
      this.clearOutdoorSelection();
    }
  }

  private focusMapToPlace(place: CampusPlace): void {
    if (this.offlineMap) {
      this.camLon = place.display.lon;
      this.camLat = place.display.lat;
      if (this.ppm < 0.32) {
        this.ppm = 0.32;
      }
      if (this.ppm > this.maxPpm) {
        this.ppm = this.maxPpm;
      }
      this.redraw();
      return;
    }
    if (!this.mapReady || this.mapController === null) {
      return;
    }
    try {
      const target = this.toGcj02(place.display.lon, place.display.lat);
      this.mapController.animateCamera(map.newLatLng(target, CAMPUS_FOCUS_ZOOM), 450);
    } catch (e) {
      hilog.error(0x0000, TAG, 'focus place error %{public}s', JSON.stringify(e));
    }
  }

  /** 选中地点用橙色图钉高亮；选中室内楼时暂时收起蓝色“室”标，避免两个图钉叠在一起。 */
  private updateSelectedMarker(place: CampusPlace): void {
    const seq = ++this.selectionSeq;
    for (const marker of this.indoorMarkers.values()) {
      try {
        marker.setVisible(true);
      } catch (e) {
        // 忽略单个标记状态异常
      }
    }
    if (this.selectedMarker !== null) {
      try {
        this.selectedMarker.remove();
      } catch (e) {
        // 标记可能随地图重建已失效
      }
      this.selectedMarker = null;
    }
    const indoorMarker = this.indoorMarkers.get(place.placeId);
    if (indoorMarker !== undefined) {
      try {
        indoorMarker.setVisible(false);
      } catch (e) {
        // 忽略
      }
    }
    if (!this.mapReady || this.mapController === null) {
      return;
    }
    const options: mapCommon.MarkerOptions = {
      position: this.toGcj02(place.display.lon, place.display.lat),
      title: place.name,
      icon: MAP_PIN_ACTIVE,
      anchorU: 0.5,
      anchorV: 0.92,
      clickable: false,
      zIndex: 10
    };
    const controller = this.mapController;
    controller.addMarker(options).then((marker: map.Marker): void => {
      if (seq === this.selectionSeq) {
        this.selectedMarker = marker;
      } else {
        marker.remove();
      }
    }).catch((e: BusinessError): void => {
      hilog.error(0x0000, TAG, 'add selected marker error %{public}s', JSON.stringify(e));
    });
  }

  
  private async requestLocationPermissions(notifyDenied: boolean): Promise<void> {
    if (this.abilityContext === null) {
      return;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const permissions: Array<Permissions> = ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'];
      const result = await atManager.requestPermissionsFromUser(this.abilityContext, permissions);
      const authResults: number[] = result.authResults;
      let anyGranted = false;
      for (const status of authResults) {
        if (status === 0) {
          anyGranted = true;
        }
      }
      this.locationGranted = anyGranted;
      if (anyGranted && this.mapController !== null) {
        try {
          this.mapController.setMyLocationEnabled(true);
          this.mapController.setMyLocationControlsEnabled(false);
        } catch (e) {
          hilog.error(0x0000, TAG, 'enable my location error %{public}s', JSON.stringify(e));
        }
      } else if (notifyDenied) {
        promptAction.showToast({ message: '未授予定位权限，请在系统设置中允许 MyCHU 使用位置信息' });
      }
    } catch (e) {
      hilog.error(0x0000, TAG, 'request location permission error %{public}s', JSON.stringify(e));
      if (notifyDenied) {
        promptAction.showToast({ message: '定位权限申请失败，请稍后重试' });
      }
    }
  }

  /** 点“定位”：打开地图蓝点，并把镜头移到当前位置；只做定位与查看，不做路线导航。 */
  private async locateMe(): Promise<void> {
    if (this.locating || this.mode !== 'outdoor') {
      return;
    }
    if (this.offlineMap) {
      await this.locateMeOffline();
      return;
    }
    if (!this.mapReady || this.mapController === null) {
      promptAction.showToast({ message: this.mapError.length > 0 ? '地图服务暂不可用' : '地图还在加载，请稍候' });
      return;
    }
    this.locating = true;
    try {
      if (!this.locationGranted) {
        await this.requestLocationPermissions(true);
        if (!this.locationGranted) {
          return;
        }
      }
      const controller = this.mapController;
      if (controller === null) {
        return;
      }
      try {
        controller.setMyLocationEnabled(true);
        controller.setMyLocationControlsEnabled(false);
      } catch (e) {
        hilog.error(0x0000, TAG, 'enable my location error %{public}s', JSON.stringify(e));
      }
      const request: geoLocationManager.SingleLocationRequest = {
        locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_ACCURACY,
        locatingTimeoutMs: 8000
      };
      const loc = await geoLocationManager.getCurrentLocation(request);
      controller.setMyLocation(loc);
      const gcj = this.toGcj02(loc.longitude, loc.latitude);
      controller.animateCamera(map.newLatLng(gcj, CAMPUS_FOCUS_ZOOM), 600);
      if (!this.pointInBoundary(loc.longitude, loc.latitude)) {
        promptAction.showToast({ message: '当前位置不在渭水校区范围内，地图仅显示校区及周边' });
      } else {
        promptAction.showToast({ message: '已定位到当前位置' });
      }
    } catch (e) {
      hilog.error(0x0000, TAG, 'locateMe error %{public}s', JSON.stringify(e));
      promptAction.showToast({ message: '定位失败，请确认已开启系统定位后重试' });
    } finally {
      this.locating = false;
    }
  }

  /** 离线校区底图下的定位：系统定位 + 本地 WGS→GCJ 转换，把蓝点和镜头移到当前位置。 */
  private async locateMeOffline(): Promise<void> {
    this.locating = true;
    try {
      if (!this.locationGranted) {
        await this.requestLocationPermissions(true);
        if (!this.locationGranted) {
          return;
        }
      }
      const request: geoLocationManager.SingleLocationRequest = {
        locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_ACCURACY,
        locatingTimeoutMs: 8000
      };
      const loc = await geoLocationManager.getCurrentLocation(request);
      const gcj = this.wgsToGcjLocal(loc.longitude, loc.latitude);
      this.userGcjLon = gcj.lon;
      this.userGcjLat = gcj.lat;
      this.hasUserLocation = true;
      this.camLon = gcj.lon;
      this.camLat = gcj.lat;
      if (this.ppm < 0.32) {
        this.ppm = 0.32;
      }
      if (this.ppm > this.maxPpm) {
        this.ppm = this.maxPpm;
      }
      this.redraw();
      if (!this.pointInBoundary(gcj.lon, gcj.lat)) {
        promptAction.showToast({ message: '当前位置不在渭水校区范围内，地图仅显示校区及周边' });
      } else {
        promptAction.showToast({ message: '已定位到当前位置（离线校区底图）' });
      }
    } catch (e) {
      hilog.error(0x0000, TAG, 'locateMeOffline error %{public}s', JSON.stringify(e));
      promptAction.showToast({ message: '定位失败，请确认已开启系统定位后重试' });
    } finally {
      this.locating = false;
    }
  }

  private drawOutdoor(): void {
    const ctx = this.ctx;
    ctx.fillStyle = '#EEF3EC';
    ctx.fillRect(0, 0, this.viewW, this.viewH);

    if (this.boundary.length >= 3) {
      this.fillStrokePolygon(this.boundary, '#E7F0E3', '#B8D2B0', 1.2);
    }

    // 水域、运动场地、休闲场地
    for (const p of this.places) {
      if (p.geometryType !== 'polygon' || p.points.length < 3) {
        continue;
      }
      if (p.layerCategory === 'water') {
        this.fillStrokePolygon(p.points, '#B9DDF2', '#84BBDC', 0.9);
      } else if (p.layerCategory === 'sport' || p.type === 'stadium') {
        this.fillStrokePolygon(p.points, '#E8D9C2', '#C6A87C', 0.9);
      } else if (p.layerCategory === 'leisure') {
        this.fillStrokePolygon(p.points, '#DDE7CE', '#A9BD8D', 0.8);
      }
    }

    // 楼宇
    for (const p of this.places) {
      if (p.type !== 'building' || p.points.length < 3) {
        continue;
      }
      const indoorKey = this.indoorKeyForPlace(p.placeId);
      const selected = this.selectedPlaceRef !== null && this.selectedPlaceRef.placeId === p.placeId;
      if (selected) {
        this.fillStrokePolygon(p.points, '#BED8FF', '#0A5CAD', 2);
      } else if (indoorKey.length > 0) {
        this.fillStrokePolygon(p.points, '#D8E5FA', '#6B94D6', 1.1);
      } else {
        this.fillStrokePolygon(p.points, '#F7F4EE', '#C9BFB1', 0.8);
      }
    }

    // POI 点
    for (const p of this.places) {
      if (p.geometryType !== 'point' || p.points.length === 0) {
        continue;
      }
      if (p.type !== 'poi' && p.layerCategory !== 'poi') {
        continue;
      }
      const x = this.sx(p.display.lon);
      const y = this.sy(p.display.lat);
      if (x < -10 || x > this.viewW + 10 || y < -10 || y > this.viewH + 10) {
        continue;
      }
      ctx.beginPath();
      ctx.arc(x, y, 3.2, 0, Math.PI * 2);
      ctx.fillStyle = '#E0793B';
      ctx.fill();
      ctx.strokeStyle = '#FFFFFF';
      ctx.lineWidth = 1;
      ctx.stroke();
    }

    this.drawOutdoorLabels();
    this.drawIndoorMarkers();
  }

  private badgeOffsetX(key: string): number {
    if (key === 'wm2') {
      return 8;
    }
    if (key === 'wh1') {
      return -4;
    }
    return 0;
  }

  private badgeOffsetY(key: string): number {
    if (key === 'wx2') {
      return -14;
    }
    if (key === 'wm2') {
      return 10;
    }
    if (key === 'wh1') {
      return 2;
    }
    return 0;
  }

  private indoorBadgePoint(m: IndoorManifest): ScreenPoint | null {
    for (const p of this.places) {
      if (p.placeId === m.buildingPlaceId) {
        return {
          x: this.sx(p.display.lon) + this.badgeOffsetX(m.key),
          y: this.sy(p.display.lat) + this.badgeOffsetY(m.key)
        };
      }
    }
    return null;
  }

  private indoorLabelPoint(key: string, bx: number, by: number): ScreenPoint {
    const nameWidth = this.textWidth(this.indoorNameFor(key), 10);
    if (key === 'wx2') {
      return { x: bx, y: by - 18 };
    }
    if (key === 'wm2') {
      return { x: bx + 11 + nameWidth / 2, y: by };
    }
    return { x: bx, y: by + 18 };
  }

  private indoorNameFor(key: string): string {
    for (const m of this.manifests) {
      if (m.key === key) {
        return m.displayName;
      }
    }
    return '';
  }

  private indoorReservedBoxes(): LabelBox[] {
    const boxes: LabelBox[] = [];
    for (const m of this.manifests) {
      const pt = this.indoorBadgePoint(m);
      if (pt === null) {
        continue;
      }
      boxes.push({ x1: pt.x - 9, y1: pt.y - 9, x2: pt.x + 9, y2: pt.y + 9 });
      const name = this.indoorNameFor(m.key);
      const lp = this.indoorLabelPoint(m.key, pt.x, pt.y);
      const w = this.textWidth(name, 10);
      boxes.push({ x1: lp.x - w / 2 - 2, y1: lp.y - 7, x2: lp.x + w / 2 + 2, y2: lp.y + 7 });
    }
    return boxes;
  }

  private drawIndoorMarkers(): void {
    const ctx = this.ctx;
    for (const m of this.manifests) {
      const pt = this.indoorBadgePoint(m);
      if (pt === null) {
        continue;
      }
      if (pt.x < -20 || pt.x > this.viewW + 20 || pt.y < -20 || pt.y > this.viewH + 20) {
        continue;
      }
      ctx.beginPath();
      ctx.arc(pt.x, pt.y, 7.5, 0, Math.PI * 2);
      ctx.fillStyle = '#0A5CAD';
      ctx.fill();
      ctx.strokeStyle = '#FFFFFF';
      ctx.lineWidth = 1.4;
      ctx.stroke();
      ctx.font = `bold ${vp2px(8)}px sans-serif`;
      ctx.fillStyle = '#FFFFFF';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText('室', pt.x, pt.y + 0.5);

      const name = this.indoorNameFor(m.key);
      const lp = this.indoorLabelPoint(m.key, pt.x, pt.y);
      ctx.font = `bold ${vp2px(10)}px sans-serif`;
      ctx.fillStyle = '#0A5CAD';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(name, lp.x, lp.y);
    }
  }

  private textWidth(text: string, fontSize: number): number {
    let width = 0;
    for (let i = 0; i < text.length; i++) {
      const code = text.charCodeAt(i);
      if (code > 255) {
        width += fontSize;
      } else if (code === 32) {
        width += fontSize * 0.3;
      } else {
        width += fontSize * 0.58;
      }
    }
    return width;
  }

  private tryDrawLabel(text: string, x: number, y: number, fontSize: number, color: string,
    bold: boolean, boxes: LabelBox[]): boolean {
    if (text.length === 0) {
      return false;
    }
    const w = this.textWidth(text, fontSize);
    const h = fontSize + 3;
    const padX = fontSize < 8 ? 1 : 2;
    const box: LabelBox = {
      x1: x - w / 2 - padX,
      y1: y - h / 2 - 1,
      x2: x + w / 2 + padX,
      y2: y + h / 2 + 1
    };
    for (const b of boxes) {
      if (box.x1 < b.x2 && box.x2 > b.x1 && box.y1 < b.y2 && box.y2 > b.y1) {
        return false;
      }
    }
    boxes.push(box);
    const ctx = this.ctx;
    ctx.font = `${bold ? 'bold ' : ''}${vp2px(fontSize)}px sans-serif`;
    ctx.fillStyle = color;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(text, x, y);
    return true;
  }

  private drawOutdoorLabels(): void {
    const boxes: LabelBox[] = this.indoorReservedBoxes();
    const topLimit = this.topInset() + 28;
    const bottomLimit = this.viewH - this.bottomInset() - 16;

    for (const label of this.sortedLabels) {
      let fontSize = 9.5;
      let color = '#59636E';
      let bold = false;
      const isIndoorName = this.indoorBuildingNames.indexOf(label.name) >= 0;
      if (isIndoorName) {
        continue;
      }

      if (label.category === 'place') {
        fontSize = 10.5;
        color = '#2F6047';
        bold = true;
      } else if (label.category === 'building') {
        if (this.ppm < 0.235) {
          continue;
        }
        fontSize = 9.2;
        color = '#4A535D';
        bold = false;
      } else if (label.category === 'sport') {
        fontSize = 9.5;
        color = '#7A5A32';
      } else if (label.category === 'water') {
        fontSize = 9.5;
        color = '#2D6B8E';
        bold = true;
      } else if (label.category === 'poi') {
        if (this.ppm < 0.33) {
          continue;
        }
        fontSize = 9;
        color = '#8A4F2A';
      } else if (label.category === 'road') {
        if (this.ppm < 0.30) {
          continue;
        }
        fontSize = 8.2;
        color = '#8A949E';
      } else if (label.category === 'landuse' || label.category === 'green') {
        if (this.ppm < 0.20) {
          continue;
        }
        fontSize = 9.3;
        color = '#66795E';
      } else if (label.category === 'leisure') {
        if (this.ppm < 0.26) {
          continue;
        }
        fontSize = 8.8;
        color = '#6F7B63';
      } else if (label.category === 'lane') {
        if (this.ppm < 0.44) {
          continue;
        }
        fontSize = 7.8;
        color = '#929BA4';
      } else {
        if (this.ppm < 0.30) {
          continue;
        }
      }

      const x = this.sx(label.coordinate.lon);
      const y = this.sy(label.coordinate.lat);
      if (x < 16 || x > this.viewW - 16 || y < topLimit || y > bottomLimit) {
        continue;
      }
      this.tryDrawLabel(label.name, x, y, fontSize, color, bold, boxes);
    }
  }

  // ======================== 室内地图绘制 ========================

  private indoorFillColor(feature: IndoorFeature): string {
    if (this.selectedFeatureRef !== null && this.selectedFeatureRef === feature) {
      return '#C4DBFF';
    }
    const rc = feature.renderClass;
    if (rc === 'floor_shell') {
      return '#F7F9FB';
    }
    if (rc === 'corridor') {
      return '#ECF3F9';
    }
    if (rc === 'void') {
      return '#FFFFFF';
    }
    if (rc === 'facility') {
      const kind = feature.kind;
      if (kind === 'stair') {
        return '#EFE3D3';
      }
      if (kind.indexOf('restroom') >= 0) {
        return '#D6E9F5';
      }
      if (kind === 'self_study' || kind === 'self_study_classroom') {
        return '#D9EED3';
      }
      if (kind === 'electrical_room') {
        return '#E6E6E6';
      }
      if (kind === 'teacher_lounge' || kind === 'duty_room') {
        return '#E8E0F2';
      }
      if (kind === 'lobby') {
        return '#F6F0E2';
      }
      return '#E7EDF2';
    }
    if (rc === 'room') {
      if (feature.kind === 'classroom') {
        return '#F7E4B2';
      }
      return '#F6E7C8';
    }
    return '#E9EEF3';
  }

  private indoorStrokeColor(feature: IndoorFeature): string {
    if (this.selectedFeatureRef !== null && this.selectedFeatureRef === feature) {
      return '#0A5CAD';
    }
    const rc = feature.renderClass;
    if (rc === 'floor_shell') {
      return '#6F7B86';
    }
    if (rc === 'corridor') {
      return '#C3D0DC';
    }
    if (rc === 'void') {
      return '#C9D2DA';
    }
    if (rc === 'room') {
      return '#B6A272';
    }
    if (rc === 'facility') {
      return '#A69A8A';
    }
    return '#B6C0CA';
  }

  private drawIndoor(): void {
    const ctx = this.ctx;
    ctx.fillStyle = '#F1F4F7';
    ctx.fillRect(0, 0, this.viewW, this.viewH);

    const polyOrder: string[] = ['floor_shell', 'corridor', 'void', 'room', 'facility'];
    for (const rc of polyOrder) {
      for (const f of this.features) {
        if (f.floor !== this.indoorFloor || f.renderClass !== rc || f.rings.length === 0) {
          continue;
        }
        const selected = this.selectedFeatureRef !== null && this.selectedFeatureRef === f;
        this.fillStrokePolygon(f.rings[0], this.indoorFillColor(f), this.indoorStrokeColor(f), selected ? 2 : 0.9);
      }
    }

    for (const f of this.features) {
      if (f.floor !== this.indoorFloor || f.renderClass !== 'wall') {
        continue;
      }
      for (const line of f.lines) {
        this.strokePolyline(line, '#4E5964', 1.15);
      }
    }

    for (const f of this.features) {
      if (f.floor !== this.indoorFloor || f.renderClass !== 'facility_detail') {
        continue;
      }
      for (const line of f.lines) {
        this.strokePolyline(line, '#8C97A1', 0.55);
      }
    }

    // 其它未归类线要素
    for (const f of this.features) {
      if (f.floor !== this.indoorFloor) {
        continue;
      }
      if (f.renderClass !== 'wall' && f.renderClass !== 'facility_detail' &&
        f.lines.length > 0) {
        for (const line of f.lines) {
          this.strokePolyline(line, '#A4AEB7', 0.6);
        }
      }
    }

    this.drawIndoorLabels();
  }

  private ringCentroidScreen(ring: MapCoordinate[]): ScreenPoint {
    let x = 0;
    let y = 0;
    for (const p of ring) {
      x += this.sx(p.lon);
      y += this.sy(p.lat);
    }
    return { x: x / Math.max(1, ring.length), y: y / Math.max(1, ring.length) };
  }

  private ringScreenBoxWidth(ring: MapCoordinate[]): number {
    let minX = Number.MAX_VALUE;
    let maxX = Number.MIN_VALUE;
    for (const p of ring) {
      const x = this.sx(p.lon);
      if (x < minX) { minX = x; }
      if (x > maxX) { maxX = x; }
    }
    return maxX - minX;
  }

  private drawIndoorLabels(): void {
    const boxes: LabelBox[] = [];
    const topLimit = 128;
    const bottomLimit = this.viewH - this.bottomInset() - 16;
    const ctx = this.ctx;

    // 房间编号优先；窄房间缩小字号并省略楼栋前缀，保证所有房间都能显示编号。
    for (const f of this.features) {
      if (f.floor !== this.indoorFloor || f.renderClass !== 'room' || f.rings.length === 0) {
        continue;
      }
      let text = f.roomCode.length > 0 ? f.roomCode : f.name;
      if (text.length === 0) {
        continue;
      }
      const roomW = this.ringScreenBoxWidth(f.rings[0]);
      let fontSize = 11;
      if (roomW < 44) {
        fontSize = 6.5;
        if (text.length > 4 && text.indexOf('WX') === 0) {
          text = text.substring(2);
        }
      } else if (roomW < 66) {
        fontSize = 9.4;
      }
      const center = this.ringCentroidScreen(f.rings[0]);
      if (center.x < 12 || center.x > this.viewW - 12 || center.y < topLimit || center.y > bottomLimit) {
        continue;
      }
      this.tryDrawLabel(text, center.x, center.y, fontSize, '#4D3B16', true, boxes);
    }

    // 设施文字
    for (const f of this.features) {
      if (f.floor !== this.indoorFloor || f.renderClass !== 'facility' || f.rings.length === 0) {
        continue;
      }
      let text = f.name;
      if (text.length === 0) {
        text = f.facilityLabel;
      }
      if (text.length === 0) {
        text = f.kind;
      }
      if (text.length === 0) {
        continue;
      }
      const center = this.ringCentroidScreen(f.rings[0]);
      if (center.x < 12 || center.x > this.viewW - 12 || center.y < topLimit || center.y > bottomLimit) {
        continue;
      }
      this.tryDrawLabel(text, center.x, center.y, 8.5, '#46515C', false, boxes);
    }
    // 避免未使用告警
    ctx.textAlign = 'center';
  }

  // ======================== 搜索与地点选择 ========================

  private normalizeText(text: string): string {
    const lower = text.toLowerCase();
    let out = '';
    for (let i = 0; i < lower.length; i++) {
      const ch = lower.charAt(i);
      if (ch === '一') {
        out += '1';
      } else if (ch === '二') {
        out += '2';
      } else if (ch === '三') {
        out += '3';
      } else if (ch === '四') {
        out += '4';
      } else if (ch === '五') {
        out += '5';
      } else if (ch === ' ' || ch === '　' || ch === '\n') {
        continue;
      } else {
        out += ch;
      }
    }
    return out;
  }

  private categoryLabel(place: CampusPlace): string {
    if (place.layerCategory === 'water') {
      return '水域';
    }
    if (place.layerCategory === 'sport' || place.type === 'stadium') {
      return '体育场馆';
    }
    if (place.layerCategory === 'leisure') {
      return '休闲场地';
    }
    if (place.type === 'building' || place.layerCategory === 'building') {
      return '楼宇';
    }
    return '校园地点';
  }

  private searchPlaces(text: string): void {
    const query = text.trim();
    const q = this.normalizeText(query);
    if (q.length === 0) {
      this.searchResults = [];
      this.showResults = false;
      return;
    }
    const results: CampusPlace[] = [];
    for (const p of this.places) {
      if (!p.searchable || p.name.length === 0) {
        continue;
      }
      let hit = this.normalizeText(p.name).indexOf(q) >= 0;
      if (!hit) {
        for (const alias of p.aliases) {
          if (this.normalizeText(alias).indexOf(q) >= 0) {
            hit = true;
            break;
          }
        }
      }
      if (hit) {
        results.push(p);
      }
    }
    results.sort((a: CampusPlace, b: CampusPlace): number => {
      const an = this.normalizeText(a.name);
      const bn = this.normalizeText(b.name);
      const as = an.indexOf(q) === 0 ? 0 : 1;
      const bs = bn.indexOf(q) === 0 ? 0 : 1;
      if (as !== bs) {
        return as - bs;
      }
      return an.length - bn.length;
    });
    this.searchResults = results.slice(0, 10);
    this.showResults = true;
    if (this.searchResults.length === 0) {
      promptAction.showToast({ message: '未找到相关地点，换个关键词试试' });
    }
  }

  private applyPendingFocus(): void {
    const text = this.pendingFocusText;
    if (text.length === 0) {
      return;
    }
    this.pendingFocusText = '';
    const normalized = this.normalizeText(text);
    let best: CampusPlace | null = null;
    let bestLen = 0;
    for (const p of this.places) {
      if (p.name.length > 0) {
        const nt = this.normalizeText(p.name);
        if (normalized.indexOf(nt) >= 0 && nt.length > bestLen) {
          best = p;
          bestLen = nt.length;
        }
      }
      for (const alias of p.aliases) {
        const nt = this.normalizeText(alias);
        if (nt.length > 0 && normalized.indexOf(nt) >= 0 && nt.length > bestLen) {
          best = p;
          bestLen = nt.length;
        }
      }
    }
    if (best !== null) {
      this.selectPlace(best, true);
      return;
    }
    this.query = text;
    this.searchPlaces(text);
    if (this.searchResults.length > 0) {
      const first = this.searchResults[0];
      this.showResults = false;
      this.selectPlace(first, true);
    }
  }

  private selectPlace(place: CampusPlace, focusMap: boolean): void {
    this.selectedPlaceRef = place;
    this.hasSelection = true;
    this.selectedName = place.name;
    this.selectedCategory = this.categoryLabel(place);
    this.selectedCoordText = `${place.display.lat.toFixed(5)}, ${place.display.lon.toFixed(5)}`;
    this.selectedIndoorKey = this.indoorKeyForPlace(place.placeId);
    this.selectedVerified = place.verified;
    this.updateSelectedMarker(place);
    if (focusMap) {
      this.focusMapToPlace(place);
    } else if (this.offlineMap) {
      this.redraw();
    }
  }

  private clearOutdoorSelection(): void {
    this.selectionSeq++;
    this.hasSelection = false;
    this.selectedPlaceRef = null;
    this.selectedIndoorKey = '';
    for (const marker of this.indoorMarkers.values()) {
      try {
        marker.setVisible(true);
      } catch (e) {
        // 忽略
      }
    }
    if (this.selectedMarker !== null) {
      try {
        this.selectedMarker.remove();
      } catch (e) {
        // 忽略
      }
      this.selectedMarker = null;
    }
    if (this.offlineMap) {
      this.redraw();
    }
  }

  private selectSearchResult(place: CampusPlace): void {
    this.showResults = false;
    this.query = place.name;
    this.selectPlace(place, true);
  }

  // ======================== 手势与点击 ========================

  private pointInScreenRing(x: number, y: number, ring: MapCoordinate[]): boolean {
    if (ring.length < 3) {
      return false;
    }
    let inside = false;
    let j = ring.length - 1;
    for (let i = 0; i < ring.length; i++) {
      const xi = this.sx(ring[i].lon);
      const yi = this.sy(ring[i].lat);
      const xj = this.sx(ring[j].lon);
      const yj = this.sy(ring[j].lat);
      const intersect = ((yi > y) !== (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi);
      if (intersect) {
        inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  private screenPolygonArea(ring: MapCoordinate[]): number {
    if (ring.length < 3) {
      return 0;
    }
    let sum = 0;
    let j = ring.length - 1;
    for (let i = 0; i < ring.length; i++) {
      const xi = this.sx(ring[i].lon);
      const yi = this.sy(ring[i].lat);
      const xj = this.sx(ring[j].lon);
      const yj = this.sy(ring[j].lat);
      sum += xj * yi - xi * yj;
      j = i;
    }
    return Math.abs(sum) / 2;
  }

  private handleOutdoorTap(x: number, y: number): void {
    let bestPoly: CampusPlace | null = null;
    let bestArea = Number.MAX_VALUE;
    let bestPoint: CampusPlace | null = null;
    let bestDist = 24;

    // 「室」徽标可直接点入室内（楼体可能是回字形，中心落在天井里）。
    for (const m of this.manifests) {
      const badge = this.indoorBadgePoint(m);
      if (badge === null) {
        continue;
      }
      const bdx = badge.x - x;
      const bdy = badge.y - y;
      if (Math.sqrt(bdx * bdx + bdy * bdy) <= 14) {
        this.enterIndoor(m.key);
        return;
      }
    }

    for (const p of this.places) {
      if (p.geometryType === 'polygon' && p.points.length >= 3) {
        if (this.pointInScreenRing(x, y, p.points)) {
          const area = this.screenPolygonArea(p.points);
          if (area < bestArea) {
            bestArea = area;
            bestPoly = p;
          }
        }
      } else if (p.geometryType === 'point' && p.points.length > 0 &&
        (p.type === 'poi' || p.layerCategory === 'poi')) {
        const dx = this.sx(p.display.lon) - x;
        const dy = this.sy(p.display.lat) - y;
        const dist = Math.sqrt(dx * dx + dy * dy);
        if (dist < bestDist) {
          bestDist = dist;
          bestPoint = p;
        }
      }
    }

    if (bestPoly !== null) {
      const indoorKey = this.indoorKeyForPlace(bestPoly.placeId);
      if (indoorKey.length > 0) {
        this.enterIndoor(indoorKey);
        return;
      }
      this.selectPlace(bestPoly, false);
      return;
    }
    if (bestPoint !== null) {
      this.selectPlace(bestPoint, false);
      return;
    }
    if (this.hasSelection) {
      this.clearOutdoorSelection();
    }
  }

  private indoorFeatureTitle(f: IndoorFeature): string {
    if (f.roomCode.length > 0) {
      return f.roomCode;
    }
    if (f.name.length > 0) {
      return f.name;
    }
    return f.facilityLabel;
  }

  private indoorKindLabel(kind: string): string {
    if (kind === 'classroom') {
      return '教室';
    }
    if (kind === 'room') {
      return '房间';
    }
    if (kind === 'stair') {
      return '楼梯';
    }
    if (kind.indexOf('restroom') >= 0) {
      return '卫生间';
    }
    if (kind === 'self_study' || kind === 'self_study_classroom') {
      return '自习区';
    }
    if (kind === 'lobby') {
      return '大厅';
    }
    if (kind === 'electrical_room') {
      return '配电室';
    }
    if (kind === 'teacher_lounge') {
      return '教师休息室';
    }
    if (kind === 'duty_room') {
      return '值班室';
    }
    if (kind === 'open_core') {
      return '中庭';
    }
    return '设施';
  }

  private handleIndoorTap(x: number, y: number): void {
    let best: IndoorFeature | null = null;
    let bestArea = Number.MAX_VALUE;
    for (const f of this.features) {
      if (f.floor !== this.indoorFloor || f.rings.length === 0) {
        continue;
      }
      if (f.renderClass !== 'room' && f.renderClass !== 'facility') {
        continue;
      }
      if (this.indoorFeatureTitle(f).length === 0) {
        continue;
      }
      if (this.pointInScreenRing(x, y, f.rings[0])) {
        const area = this.screenPolygonArea(f.rings[0]);
        if (area < bestArea) {
          bestArea = area;
          best = f;
        }
      }
    }
    if (best !== null) {
      this.selectedFeatureRef = best;
      this.hasIndoorSelection = true;
      this.indoorSelectedTitle = this.indoorFeatureTitle(best);
      const kindLabel = this.indoorKindLabel(best.kind.length > 0 ? best.kind : best.spaceType);
      this.indoorSelectedSub = `${this.indoorFloor}楼 · ${kindLabel}`;
    } else {
      this.selectedFeatureRef = null;
      this.hasIndoorSelection = false;
    }
    this.redraw();
  }

  private enterIndoor(key: string): void {
    let manifest: IndoorManifest | null = null;
    for (const m of this.manifests) {
      if (m.key === key) {
        manifest = m;
        break;
      }
    }
    if (manifest === null || this.abilityContext === null) {
      return;
    }
    let features: IndoorFeature[] | undefined = this.indoorCache.get(key);
    if (features === undefined) {
      try {
        features = CampusMapService.loadIndoorFeatures(this.abilityContext, key);
        this.indoorCache.set(key, features);
      } catch (e) {
        hilog.info(0x0000, TAG, 'indoor load error key=%{public}s err=%{public}s', key, JSON.stringify(e));
        promptAction.showToast({ message: '室内地图数据加载失败' });
        return;
      }
    }
    this.features = features;
    this.indoorKey = key;
    this.indoorName = manifest.displayName;
    this.indoorFloors = manifest.floors.slice();
    this.indoorFloor = manifest.defaultFloor;
    this.selectedFeatureRef = null;
    this.hasIndoorSelection = false;
    this.showResults = false;
    this.clearOutdoorSelection();
    if (this.offlineMap && this.mode === 'outdoor') {
      this.outdoorCamLon = this.camLon;
      this.outdoorCamLat = this.camLat;
      this.outdoorPpm = this.ppm;
    }
    this.mode = 'indoor';
    this.fitIndoorCamera(manifest);
    this.redraw();
    hilog.info(0x0000, TAG, 'indoor enter key=%{public}s features=%{public}d', key, this.features.length);
  }

  private exitIndoor(): void {
    this.mode = 'outdoor';
    this.selectedFeatureRef = null;
    this.hasIndoorSelection = false;
    this.features = [];
    if (this.locationGranted && this.mapController !== null) {
      try {
        this.mapController.setMyLocationEnabled(true);
        this.mapController.setMyLocationControlsEnabled(false);
      } catch (e) {
        hilog.error(0x0000, TAG, 're-enable my location error %{public}s', JSON.stringify(e));
      }
    }
    if (this.offlineMap) {
      if (this.outdoorPpm > 0) {
        this.camLon = this.outdoorCamLon;
        this.camLat = this.outdoorCamLat;
        this.ppm = this.outdoorPpm;
      }
      setTimeout(() => {
        this.redraw();
      }, 60);
    }
  }

  private switchFloor(floor: number): void {
    if (this.indoorFloor === floor) {
      return;
    }
    this.indoorFloor = floor;
    this.selectedFeatureRef = null;
    this.hasIndoorSelection = false;
    this.redraw();
  }

  private zoomBy(factor: number): void {
    if (this.mode === 'outdoor') {
      if (this.offlineMap) {
        let nextPpm = this.ppm * factor;
        if (nextPpm < this.minPpm) {
          nextPpm = this.minPpm;
        }
        if (nextPpm > this.maxPpm) {
          nextPpm = this.maxPpm;
        }
        this.ppm = nextPpm;
        this.redraw();
        return;
      }
      if (!this.mapReady || this.mapController === null) {
        return;
      }
      try {
        const update = factor > 1 ? map.zoomIn() : map.zoomOut();
        this.mapController.animateCamera(update, 220);
      } catch (e) {
        hilog.error(0x0000, TAG, 'zoom map error %{public}s', JSON.stringify(e));
      }
      return;
    }
    let next = this.ppm * factor;
    if (next < this.minPpm) {
      next = this.minPpm;
    }
    if (next > this.maxPpm) {
      next = this.maxPpm;
    }
    this.ppm = next;
    this.redraw();
  }

  private resetCamera(): void {
    if (this.mode === 'outdoor' && this.offlineMap) {
      this.fitOutdoorCamera();
      this.redraw();
      return;
    }
    if (this.mode === 'indoor') {
      this.fitIndoorCameraByKey(this.indoorKey);
      this.redraw();
      return;
    }
    if (this.mapReady && this.mapController !== null) {
      try {
        this.mapController.animateCamera(map.newLatLng(this.campusCenterGcj, CAMPUS_INIT_ZOOM), 420);
      } catch (e) {
        hilog.error(0x0000, TAG, 'reset map camera error %{public}s', JSON.stringify(e));
      }
    }
  }

  // ======================== UI ========================

  @Builder
  private topSearchBar() {
    Row({ space: 8 }) {
      if (this.showBack) {
        Text('‹')
          .fontSize(28)
          .fontColor(AppColor.text)
          .width(42)
          .height(42)
          .textAlign(TextAlign.Center)
          .backgroundColor(AppColor.glass)
          .borderRadius(21)
          .shadow({ radius: 10, color: 'rgba(0,30,59,0.14)', offsetY: 3 })
          .onClick(() => {
            router.back();
          })
      }
      Row({ space: 6 }) {
        Text('⌕')
          .fontSize(19)
          .fontColor(AppColor.textSecondary)
        TextInput({ text: this.query, placeholder: '搜索渭水校区地点' })
          .fontSize(14)
          .fontColor(AppColor.text)
          .placeholderColor(AppColor.textTertiary)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .height(42)
          .layoutWeight(1)
          .enterKeyType(EnterKeyType.Search)
          .onChange((value: string) => {
            this.query = value;
            if (value.trim().length === 0) {
              this.showResults = false;
              this.searchResults = [];
            }
          })
          .onSubmit(() => {
            this.searchPlaces(this.query);
          })
        if (this.query.length > 0) {
          Text('×')
            .fontSize(18)
            .fontColor(AppColor.textSecondary)
            .width(26)
            .height(32)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.query = '';
              this.showResults = false;
              this.searchResults = [];
            })
        } else {
          Text('搜索')
            .fontSize(13)
            .fontColor(AppColor.seed)
            .padding({ left: 4, right: 4 })
            .onClick(() => {
              this.searchPlaces(this.query);
            })
        }
      }
      .layoutWeight(1)
      .height(46)
      .padding({ left: 14, right: 10 })
      .backgroundColor(AppColor.glass)
      .borderRadius(23)
      .shadow({ radius: 12, color: 'rgba(0,30,59,0.16)', offsetY: 4 })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10 })
  }

  @Builder
  private searchResultCard() {
    if (this.showResults && this.searchResults.length > 0) {
      Column() {
        ForEach(this.searchResults, (item: CampusPlace, index: number) => {
          Row() {
            Column({ space: 2 }) {
              Text(item.name)
                .fontSize(14)
                .fontWeight(index === 0 ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(AppColor.text)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              Text(this.categoryLabel(item))
                .fontSize(11)
                .fontColor(AppColor.textSecondary)
                .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Text('›')
              .fontSize(20)
              .fontColor(AppColor.textTertiary)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .onClick(() => {
            this.selectSearchResult(item);
          })
        }, (item: CampusPlace) => item.placeId)
      }
      .width(this.viewW > 0 ? this.viewW - 28 : 338)
      .constraintSize({ maxHeight: 300 })
      .backgroundColor(AppColor.glassStrong)
      .borderRadius(16)
      .shadow({ radius: 16, color: 'rgba(0,30,59,0.18)', offsetY: 6 })
      .position({ left: 14, top: 68 })
    }
  }

  @Builder
  private outdoorHint() {
    if (!(this.showResults && this.searchResults.length > 0) && this.mapError.length === 0) {
      Row({ space: 5 }) {
        Text('渭水校区')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
        Text(this.mapReady ? '· 蓝色“室”标可进室内' : '· 地图加载中…')
          .fontSize(10.5)
          .fontColor(AppColor.textSecondary)
      }
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .backgroundColor(AppColor.glassSoft)
      .borderRadius(12)
      .position({ left: 14, top: 68 })
    }
  }

  @Builder
  private mapErrorBanner() {
    if (this.mapError.length > 0) {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text(this.offlineMap ? '离线校区地图' : '地图底图暂时不可用')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.offlineMap ? AppColor.seed : AppColor.error)
          Text(this.offlineMap ? `${this.mapError} · 已切本地校区底图，定位/搜索/室内可用` :
            `${this.mapError} · 仍可搜索并进入室内地图`)
            .fontSize(10.5)
            .fontColor(AppColor.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text(this.offlineMap ? '重试花瓣' : '重试')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.seed)
          .padding({ left: 10, right: 8, top: 6, bottom: 6 })
          .onClick(() => {
            this.retryPetalMap();
          })
      }
      .width(this.viewW > 0 ? Math.min(340, this.viewW - 28) : 330)
      .padding({ left: 12, right: 8, top: 8, bottom: 8 })
      .backgroundColor(AppColor.glass)
      .borderRadius(12)
      .shadow({ radius: 10, color: 'rgba(0,30,59,0.12)', offsetY: 2 })
      .position({ left: 14, top: 68 })
    }
  }

  @Builder
  private mapControls() {
    Column({ space: 10 }) {
      if (this.mode === 'outdoor') {
        Button(this.locating ? '定位中' : '定位')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .width(56)
          .height(44)
          .padding(0)
          .backgroundColor(this.locating ? '#6F9FD8' : AppColor.seed)
          .borderRadius(22)
          .shadow({ radius: 10, color: 'rgba(10,92,173,0.28)', offsetY: 3 })
          .enabled(!this.locating)
          .onClick(() => {
            this.locateMe();
          })
      }
      Button('＋')
        .fontSize(20)
        .fontColor(AppColor.text)
        .width(44)
        .height(44)
        .padding(0)
        .backgroundColor(AppColor.glass)
        .borderRadius(22)
        .shadow({ radius: 10, color: 'rgba(0,30,59,0.16)', offsetY: 3 })
        .onClick(() => {
          this.zoomBy(1.45);
        })
      Button('－')
        .fontSize(20)
        .fontColor(AppColor.text)
        .width(44)
        .height(44)
        .padding(0)
        .backgroundColor(AppColor.glass)
        .borderRadius(22)
        .shadow({ radius: 10, color: 'rgba(0,30,59,0.16)', offsetY: 3 })
        .onClick(() => {
          this.zoomBy(1 / 1.45);
        })
      Button('◎')
        .fontSize(18)
        .fontColor(AppColor.seed)
        .width(44)
        .height(44)
        .padding(0)
        .backgroundColor(AppColor.glass)
        .borderRadius(22)
        .shadow({ radius: 10, color: 'rgba(0,30,59,0.16)', offsetY: 3 })
        .onClick(() => {
          this.resetCamera();
        })
    }
    .alignItems(HorizontalAlign.End)
    .position({ right: 14, top: 148 })
  }

  @Builder
  private attribution() {
    if (!this.hasSelection && ((this.offlineMap && this.mode === 'outdoor') ||
      (this.mapReady && this.mapError.length === 0))) {
      Text(this.offlineMap ? '底图 · 离线校区地图' : '底图 · 花瓣地图')
        .fontSize(9)
        .fontColor(AppColor.textSecondary)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .backgroundColor(AppColor.glassSoft)
        .borderRadius(8)
        .position({ left: 14, bottom: this.bottomInset() + 2 })
    }
  }

  @Builder
  private outdoorSelectionCard() {
    if (this.hasSelection) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Row({ space: 7 }) {
            Text(this.selectedName)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 210 })
            if (this.selectedVerified) {
              Text('位置已确认')
                .fontSize(10)
                .fontColor('#2E7D32')
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor('#E6F4EA')
                .borderRadius(8)
            }
          }
          Text(`${this.selectedCategory} · ${this.selectedCoordText}`)
            .fontSize(11)
            .fontColor(AppColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.selectedIndoorKey.length > 0) {
          Button('室内地图')
            .fontSize(12)
            .fontColor(Color.White)
            .height(34)
            .padding({ left: 12, right: 12 })
            .backgroundColor(AppColor.seed)
            .onClick(() => {
              this.enterIndoor(this.selectedIndoorKey);
            })
        }
        Text('×')
          .fontSize(20)
          .fontColor(AppColor.textSecondary)
          .width(30)
          .height(34)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.clearOutdoorSelection();
          })
      }
      .width(this.viewW > 0 ? this.viewW - 28 : 338)
      .padding({ left: 14, right: 10, top: 12, bottom: 12 })
      .backgroundColor(AppColor.glassStrong)
      .borderRadius(18)
      .shadow({ radius: 18, color: 'rgba(0,30,59,0.18)', offsetY: 6 })
      .position({ left: 14, bottom: this.bottomInset() })
    }
  }

  @Builder
  private indoorHeader() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('‹')
          .fontSize(28)
          .fontColor(AppColor.text)
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .backgroundColor(AppColor.glass)
          .borderRadius(20)
          .shadow({ radius: 10, color: 'rgba(0,30,59,0.14)', offsetY: 3 })
          .onClick(() => {
            this.exitIndoor();
          })
        Column({ space: 1 }) {
          Text(this.indoorName)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColor.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text('室内地图 · 渭水校区')
            .fontSize(11)
            .fontColor(AppColor.textSecondary)
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('退出室内')
          .fontSize(12)
          .fontColor(AppColor.seed)
          .padding({ left: 10, right: 12, top: 7, bottom: 7 })
          .backgroundColor(AppColor.glass)
          .borderRadius(16)
          .onClick(() => {
            this.exitIndoor();
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        ForEach(this.indoorFloors, (floor: number) => {
          Text(`${floor}楼`)
            .fontSize(13)
            .fontWeight(this.indoorFloor === floor ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.indoorFloor === floor ? Color.White : AppColor.text)
            .height(32)
            .padding({ left: 16, right: 16 })
            .textAlign(TextAlign.Center)
            .backgroundColor(this.indoorFloor === floor ? AppColor.seed : AppColor.glass)
            .borderRadius(16)
            .shadow({ radius: 8, color: 'rgba(0,30,59,0.12)', offsetY: 2 })
            .onClick(() => {
              this.switchFloor(floor);
            })
        }, (floor: number) => `${floor}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 6 })
  }

  @Builder
  private indoorSelectionCard() {
    if (this.hasIndoorSelection) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(this.indoorSelectedTitle)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColor.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.indoorSelectedSub)
            .fontSize(12)
            .fontColor(AppColor.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('×')
          .fontSize(20)
          .fontColor(AppColor.textSecondary)
          .width(30)
          .height(34)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.selectedFeatureRef = null;
            this.hasIndoorSelection = false;
            this.redraw();
          })
      }
      .width(this.viewW > 0 ? this.viewW - 28 : 338)
      .padding({ left: 14, right: 10, top: 12, bottom: 12 })
      .backgroundColor(AppColor.glassStrong)
      .borderRadius(18)
      .shadow({ radius: 18, color: 'rgba(0,30,59,0.18)', offsetY: 6 })
      .position({ left: 14, bottom: this.bottomInset() })
    } else {
      Text('点击房间可查看编号与用途 · 双指缩放')
        .fontSize(10.5)
        .fontColor(AppColor.textSecondary)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .backgroundColor(AppColor.glassSoft)
        .borderRadius(10)
        .position({ left: 14, bottom: this.bottomInset() + 2 })
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 花瓣地图可用时直接常驻在底层；进入室内只隐藏不销毁，退出室内回到原镜头。
      // 花瓣地图失败/超时时卸载它并切换到本地 Campus Canvas 离线校区底图（可重试恢复花瓣地图）。
      if (!this.offlineMap) {
        MapComponent({ mapOptions: this.mapOptions, mapCallback: this.mapCallback })
          .width('100%')
          .height('100%')
          .visibility(this.mode === 'outdoor' ? Visibility.Visible : Visibility.None)
      }

      if (this.mode === 'indoor' || (this.mode === 'outdoor' && this.offlineMap)) {
        Canvas(this.ctx)
          .width('100%')
          .height('100%')
          .onReady(() => {
            this.canvasReady = true;
            if (this.ctx.width > 0 && this.ctx.height > 0) {
              this.viewW = this.ctx.width;
              this.viewH = this.ctx.height;
            }
            if (this.mode === 'outdoor') {
              this.fitOutdoorCamera();
              this.cameraInitialized = true;
            } else {
              this.fitIndoorCameraByKey(this.indoorKey);
            }
            hilog.info(0x0000, TAG, 'campus canvas ready mode=%{public}s w=%{public}s h=%{public}s',
              this.mode, `${this.viewW}`, `${this.viewH}`);
            this.redraw();
          })
          .gesture(
            GestureGroup(GestureMode.Parallel,
              PanGesture({ fingers: 1, distance: 4 })
                .onActionStart(() => {
                  this.panStartLon = this.camLon;
                  this.panStartLat = this.camLat;
                })
                .onActionUpdate((event: GestureEvent) => {
                  this.camLon = this.panStartLon - event.offsetX / (this.ppm * this.mPerLon);
                  this.camLat = this.panStartLat + event.offsetY / (this.ppm * this.mPerLat);
                  this.redraw();
                }),
              PinchGesture({ fingers: 2, distance: 4 })
                .onActionStart(() => {
                  this.pinchStartPpm = this.ppm;
                })
                .onActionUpdate((event: GestureEvent) => {
                  let next = this.pinchStartPpm * event.scale;
                  if (next < this.minPpm) {
                    next = this.minPpm;
                  }
                  if (next > this.maxPpm) {
                    next = this.maxPpm;
                  }
                  this.ppm = next;
                  this.redraw();
                }),
              TapGesture({ count: 1 })
                .onAction((event: GestureEvent) => {
                  if (event.fingerList.length > 0) {
                    const finger = event.fingerList[0];
                    if (this.mode === 'indoor') {
                      this.handleIndoorTap(finger.localX, finger.localY);
                    } else if (this.offlineMap) {
                      this.handleOutdoorTap(finger.localX, finger.localY);
                    }
                  }
                })
            )
          )
      }

      // 深色模式下在底栏后方铺一层由透明到深色的渐变：地图底图始终浅色，避免 HdsTabs 自适应材质把悬浮底栏染成浅玻璃导致浅色图标/文字看不清。
      if (!this.showBack && AppTheme.isDark) {
        Column()
          .width('100%')
          .height(190)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [
              ['rgba(15,18,23,0.00)', 0.0],
              ['rgba(15,18,23,0.55)', 0.55],
              ['rgba(15,18,23,0.92)', 1.0]
            ]
          })
          .position({ left: 0, bottom: 0 })
          .hitTestBehavior(HitTestMode.None)
      }

      if (this.mode === 'outdoor') {
        this.topSearchBar()
        this.searchResultCard()
        this.outdoorHint()
        if (!(this.showResults && this.searchResults.length > 0)) {
          this.mapErrorBanner()
          this.mapControls()
        }
        this.outdoorSelectionCard()
        this.attribution()
      } else {
        this.indoorHeader()
        this.mapControls()
        this.indoorSelectionCard()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F2F5F1')
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const w = Number(newValue.width);
      const h = Number(newValue.height);
      if (w > 0 && h > 0) {
        this.viewW = w;
        this.viewH = h;
      }
    })
  }
}

/** 从课表/考试等页面跳转进入的地图页。 */
@Entry
@Component
struct CampusMapPage {
  @State showBack: boolean = true;
  @State focusText: string = '';

  aboutToAppear(): void {
    try {
      const raw = router.getParams();
      if (raw !== undefined && raw !== null) {
        const params = raw as Record<string, Object>;
        if (params['fromMapLink'] === true) {
          this.showBack = true;
          const text = params['focusText'];
          if (text !== undefined && text !== null) {
            this.focusText = `${text}`;
          }
        }
      }
    } catch (e) {
      // 无路由参数时按普通地图页打开。
    }
  }

  build() {
    Column() {
      CampusMapView({ showBack: this.showBack, initialFocus: this.focusText })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}