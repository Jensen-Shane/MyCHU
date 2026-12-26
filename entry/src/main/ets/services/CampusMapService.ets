import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

/** 经纬度坐标（WGS84，与原版地图语义数据一致）。 */
export interface MapCoordinate {
  lon: number;
  lat: number;
}

export interface MapBounds {
  west: number;
  south: number;
  east: number;
  north: number;
}

/** 渭水校区室外地点（楼宇、体育场、水域、POI）。 */
export interface CampusPlace {
  placeId: string;
  name: string;
  type: string;
  layerCategory: string;
  geometryType: string;
  points: MapCoordinate[];
  display: MapCoordinate;
  aliases: string[];
  verified: boolean;
  searchable: boolean;
}

/** 室外文字标签（教学楼/道路/广场/商铺等）。 */
export interface CampusLabel {
  id: string;
  name: string;
  coordinate: MapCoordinate;
  category: string;
  priority: number;
  scope: string;
}

/** 室内楼栋清单。 */
export interface IndoorManifest {
  key: string;
  displayName: string;
  buildingPlaceId: string;
  floors: number[];
  defaultFloor: number;
  bounds: MapBounds;
}

/** 室内楼层要素（房间、走廊、设施、墙体等）。 */
export interface IndoorFeature {
  floor: number;
  renderClass: string;
  kind: string;
  name: string;
  roomCode: string;
  facilityLabel: string;
  spaceType: string;
  indoorSpaceId: string;
  geometryType: string;
  rings: MapCoordinate[][];
  lines: MapCoordinate[][];
}

export const INDOOR_BUILDING_KEYS: string[] = ['wh1', 'wm2', 'wx2', 'wx3'];

function asString(value: Object | undefined | null): string {
  if (value === undefined || value === null) {
    return '';
  }
  return `${value}`;
}

function asNumber(value: Object | undefined | null, fallback: number): number {
  if (value === undefined || value === null) {
    return fallback;
  }
  const result = Number(value);
  return isNaN(result) ? fallback : result;
}

function asArray(value: Object | undefined | null): Object[] {
  if (value === undefined || value === null) {
    return [];
  }
  return value as Object[];
}

/**
 * 渭水校区地图数据读取：直接解析原版 assets/maps 下的语义数据，不依赖 Mapbox 或作者私有云。
 */
export class CampusMapService {
  private static readText(ctx: common.UIAbilityContext, path: string): string {
    const bytes = ctx.resourceManager.getRawFileContentSync(path);
    const decoder = util.TextDecoder.create('utf-8');
    let text = decoder.decodeToString(bytes);
    if (text.length > 0 && text.charCodeAt(0) === 0xFEFF) {
      text = text.substring(1);
    }
    return text;
  }

  private static parseCoordinate(raw: Object): MapCoordinate {
    const pair = raw as Object[];
    if (pair.length < 2) {
      return { lon: 0, lat: 0 };
    }
    return { lon: asNumber(pair[0], 0), lat: asNumber(pair[1], 0) };
  }

  private static parseCoordinateList(raw: Object): MapCoordinate[] {
    const list: MapCoordinate[] = [];
    const arr = asArray(raw);
    for (const item of arr) {
      list.push(CampusMapService.parseCoordinate(item));
    }
    return list;
  }

  /** 读取渭水校区边界多边形。 */
  static loadWeishuiBoundary(ctx: common.UIAbilityContext): MapCoordinate[] {
    const text = CampusMapService.readText(ctx, 'maps/weishui/boundary.geojson');
    const root = JSON.parse(text) as Record<string, Object>;
    const features = asArray(root['features']);
    if (features.length === 0) {
      return [];
    }
    const feature = features[0] as Record<string, Object>;
    const geometry = feature['geometry'] as Record<string, Object>;
    const coordinates = asArray(geometry['coordinates']);
    if (coordinates.length === 0) {
      return [];
    }
    return CampusMapService.parseCoordinateList(coordinates[0]);
  }

  /** 读取渭水校区室外地点（147 个：楼宇、体育场馆、水域、POI）。 */
  static loadWeishuiPlaces(ctx: common.UIAbilityContext): CampusPlace[] {
    const text = CampusMapService.readText(ctx, 'maps/weishui/places.json');
    const root = JSON.parse(text) as Record<string, Object>;
    const rawPlaces = asArray(root['places']);
    const places: CampusPlace[] = [];
    for (const raw of rawPlaces) {
      const map = raw as Record<string, Object>;
      const points: MapCoordinate[] = [];
      for (const item of asArray(map['geometry'])) {
        points.push(CampusMapService.parseCoordinate(item));
      }
      let display: MapCoordinate = { lon: 0, lat: 0 };
      const dc = asArray(map['display_coordinate']);
      if (dc.length >= 2) {
        display = { lon: asNumber(dc[0], 0), lat: asNumber(dc[1], 0) };
      } else if (points.length > 0) {
        display = points[0];
      }
      const aliases: string[] = [];
      for (const alias of asArray(map['aliases'])) {
        const textAlias = asString(alias);
        if (textAlias.length > 0) {
          aliases.push(textAlias);
        }
      }
      places.push({
        placeId: asString(map['place_id']),
        name: asString(map['name']),
        type: asString(map['type']),
        layerCategory: asString(map['layer_category']),
        geometryType: asString(map['geometry_type']),
        points: points,
        display: display,
        aliases: aliases,
        verified: map['verified'] === true,
        searchable: map['searchable'] !== false
      });
    }
    return places;
  }

  /** 读取渭水校区文字标签（只保留校园内部标签）。 */
  static loadWeishuiLabels(ctx: common.UIAbilityContext): CampusLabel[] {
    const text = CampusMapService.readText(ctx, 'maps/weishui/labels.json');
    const root = JSON.parse(text) as Record<string, Object>;
    const rawLabels = asArray(root['labels']);
    const labels: CampusLabel[] = [];
    for (const raw of rawLabels) {
      const map = raw as Record<string, Object>;
      if (map['visible'] === false) {
        continue;
      }
      const coord = asArray(map['coordinate']);
      if (coord.length < 2) {
        continue;
      }
      const scope = asString(map['scope']);
      if (scope !== 'inside') {
        continue;
      }
      const name = asString(map['name']);
      if (name.length === 0) {
        continue;
      }
      labels.push({
        id: asString(map['id']),
        name: name,
        coordinate: { lon: asNumber(coord[0], 0), lat: asNumber(coord[1], 0) },
        category: asString(map['category']),
        priority: asNumber(map['priority'], 0),
        scope: scope
      });
    }
    return labels;
  }

  /** 读取四栋可进入室内的楼栋清单。 */
  static loadIndoorManifests(ctx: common.UIAbilityContext): IndoorManifest[] {
    const manifests: IndoorManifest[] = [];
    for (const key of INDOOR_BUILDING_KEYS) {
      try {
        const text = CampusMapService.readText(ctx, `maps/indoor/${key}/manifest.json`);
        const map = JSON.parse(text) as Record<string, Object>;
        const floors: number[] = [];
        for (const f of asArray(map['floors'])) {
          floors.push(asNumber(f, 1));
        }
        const bounds = map['bounds'] as Record<string, Object>;
        manifests.push({
          key: key,
          displayName: asString(map['displayName']),
          buildingPlaceId: asString(map['buildingPlaceId']),
          floors: floors,
          defaultFloor: asNumber(map['defaultFloor'], 1),
          bounds: {
            west: asNumber(bounds['west'], 0),
            south: asNumber(bounds['south'], 0),
            east: asNumber(bounds['east'], 0),
            north: asNumber(bounds['north'], 0)
          }
        });
      } catch (e) {
        // 某栋楼数据异常不影响其他楼栋。
      }
    }
    return manifests;
  }

  /** 读取某栋楼的室内运行时几何。 */
  static loadIndoorFeatures(ctx: common.UIAbilityContext, key: string): IndoorFeature[] {
    const text = CampusMapService.readText(ctx, `maps/indoor/${key}/runtime.geojson`);
    const root = JSON.parse(text) as Record<string, Object>;
    const rawFeatures = asArray(root['features']);
    const features: IndoorFeature[] = [];
    for (const raw of rawFeatures) {
      const feature = raw as Record<string, Object>;
      const props = feature['properties'] as Record<string, Object>;
      const geometry = feature['geometry'] as Record<string, Object>;
      const geomType = asString(geometry['type']);
      const coords = asArray(geometry['coordinates']);
      const rings: MapCoordinate[][] = [];
      const lines: MapCoordinate[][] = [];

      if (geomType === 'Polygon') {
        if (coords.length > 0) {
          rings.push(CampusMapService.parseCoordinateList(coords[0]));
        }
      } else if (geomType === 'LineString') {
        lines.push(CampusMapService.parseCoordinateList(geometry['coordinates'] as Object));
      } else if (geomType === 'MultiLineString') {
        for (const lineRaw of coords) {
          lines.push(CampusMapService.parseCoordinateList(lineRaw));
        }
      }

      features.push({
        floor: asNumber(props['floor'], 1),
        renderClass: asString(props['render_class']),
        kind: asString(props['kind']),
        name: asString(props['name']),
        roomCode: asString(props['room_code']),
        facilityLabel: asString(props['facility_label']),
        spaceType: asString(props['space_type']),
        indoorSpaceId: asString(props['indoor_space_id']),
        geometryType: geomType,
        rings: rings,
        lines: lines
      });
    }
    return features;
  }
}