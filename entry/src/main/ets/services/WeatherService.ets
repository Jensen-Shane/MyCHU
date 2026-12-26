import { HttpClient, HttpResult } from '../common/HttpClient';
import { Endpoints } from '../common/Endpoints';

export interface WeatherNow {
  temperature: number;
  apparent: number;
  humidity: number;
  windSpeed: number;
  weatherCode: number;
  high: number;
  low: number;
  text: string;
  icon: string;
}

interface OpenMeteoCurrent {
  temperature_2m: number;
  apparent_temperature: number;
  relative_humidity_2m: number;
  wind_speed_10m: number;
  weather_code: number;
}

interface OpenMeteoDaily {
  temperature_2m_max: number[];
  temperature_2m_min: number[];
}

interface OpenMeteoResponse {
  current: OpenMeteoCurrent;
  daily: OpenMeteoDaily;
}

/**
 * 渭水校区实时天气，使用原版同款免密钥公共接口 open-meteo。
 */
export class WeatherService {
  private static cached: WeatherNow | null = null;
  private static cachedAt: number = 0;

  static peek(): WeatherNow | null {
    return WeatherService.cached;
  }

  static async fetch(force: boolean = false): Promise<WeatherNow | null> {
    const now = Date.now();
    if (!force && WeatherService.cached !== null && now - WeatherService.cachedAt < 10 * 60 * 1000) {
      return WeatherService.cached;
    }
    const lat = Endpoints.weishuiLatitude;
    const lon = Endpoints.weishuiLongitude;
    const u = `${Endpoints.openMeteoForecast}?latitude=${lat}&longitude=${lon}` +
      '&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code' +
      '&daily=temperature_2m_max,temperature_2m_min&timezone=Asia%2FShanghai&forecast_days=1';
    try {
      const res: HttpResult = await HttpClient.get(u);
      if (res.status !== 200) {
        return WeatherService.cached;
      }
      const parsed = JSON.parse(res.body) as OpenMeteoResponse;
      const cur = parsed.current;
      const w: WeatherNow = {
        temperature: Math.round(cur.temperature_2m),
        apparent: Math.round(cur.apparent_temperature),
        humidity: Math.round(cur.relative_humidity_2m),
        windSpeed: Math.round(cur.wind_speed_10m),
        weatherCode: cur.weather_code,
        high: Math.round(parsed.daily.temperature_2m_max[0]),
        low: Math.round(parsed.daily.temperature_2m_min[0]),
        text: WeatherService.describe(cur.weather_code),
        icon: WeatherService.iconOf(cur.weather_code)
      };
      WeatherService.cached = w;
      WeatherService.cachedAt = now;
      return w;
    } catch (e) {
      return WeatherService.cached;
    }
  }

  static describe(code: number): string {
    if (code === 0) {
      return '晴';
    }
    if (code === 1) {
      return '晴间多云';
    }
    if (code === 2) {
      return '多云';
    }
    if (code === 3) {
      return '阴';
    }
    if (code === 45 || code === 48) {
      return '雾';
    }
    if (code >= 51 && code <= 57) {
      return '毛毛雨';
    }
    if (code >= 61 && code <= 67) {
      return '雨';
    }
    if (code >= 71 && code <= 77) {
      return '雪';
    }
    if (code >= 80 && code <= 82) {
      return '阵雨';
    }
    if (code === 85 || code === 86) {
      return '阵雪';
    }
    if (code >= 95) {
      return '雷阵雨';
    }
    return '多云';
  }

  static iconOf(code: number): string {
    if (code === 0 || code === 1) {
      return '☀️';
    }
    if (code === 2 || code === 3) {
      return '⛅';
    }
    if (code === 45 || code === 48) {
      return '🌫️';
    }
    if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
      return '🌧️';
    }
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) {
      return '❄️';
    }
    if (code >= 95) {
      return '⛈️';
    }
    return '⛅';
  }
}