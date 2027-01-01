import { wifiManager } from '@kit.ConnectivityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConfig } from '../../entryability/AppState';
import { cardManager } from './CardManageUtil';

const DOMAIN = 0xA003;
const TAG = 'TrustedWifiManager';
const MAX_TRUSTED_WIFI = 32;

export function normalizeWifiName(raw: string): string {
  const trimmed = raw.trim().replace(/^"+|"+$/g, '');
  if (!trimmed || trimmed.toLowerCase().includes('unknown ssid')) return '';
  return trimmed;
}

export function parseTrustedWifiSsids(raw?: string): string[] {
  if (!raw || !raw.trim()) return [];
  try {
    const parsed = JSON.parse(raw) as string[];
    if (!Array.isArray(parsed)) return [];
    const seen = new Set<string>();
    const out: string[] = [];
    for (const item of parsed) {
      if (typeof item !== 'string') continue;
      const clean = normalizeWifiName(item);
      if (clean && !seen.has(clean)) {
        seen.add(clean);
        out.push(clean);
      }
      if (out.length >= MAX_TRUSTED_WIFI) break;
    }
    return out;
  } catch (_) {
    return [];
  }
}

/**
 * 信任 Wi-Fi 按需暂停管理器。
 * 仅使用普通权限 ohos.permission.GET_WIFI_INFO（零受限 ACL、无需定位权限），
 * 当设备接入列表中的受信任 Wi-Fi（如家中/公司已部署旁路由的网络）时自动断开 VPN。
 */
export class TrustedWifiManager {
  private watching: boolean = false;
  private currentSsid: string = '';
  private onTrustedJoined?: (ssid: string) => void;

  private readonly connectionListener = (state: number): void => {
    // 1 = connected, 0 = disconnected
    if (state === 1) {
      this.refreshCurrentSsid().then((ssid: string) => {
        if (ssid && this.isEnabled() && this.getSsids().includes(ssid)) {
          hilog.info(DOMAIN, TAG, `已接入受信任 Wi-Fi "${ssid}"，触发按需断开 VPN`);
          this.onTrustedJoined?.(ssid);
        }
      }).catch(() => {});
    } else {
      this.currentSsid = '';
    }
  };

  init(onTrustedJoined: (ssid: string) => void): void {
    this.onTrustedJoined = onTrustedJoined;
    this.syncWatcher();
    void this.refreshCurrentSsid();
  }

  isWifiApiAvailable(): boolean {
    try {
      return canIUse('SystemCapability.Communication.WiFi.STA');
    } catch (_) {
      return false;
    }
  }

  isEnabled(): boolean {
    const cfg = AppStorage.get<AppConfig>('appConfig') || cardManager.getAppConfig();
    return cfg?.trustedWifiEnabled === true;
  }

  getSsids(): string[] {
    const cfg = AppStorage.get<AppConfig>('appConfig') || cardManager.getAppConfig();
    return parseTrustedWifiSsids(cfg?.trustedWifiSsids);
  }

  getCurrentSsidCached(): string {
    return this.currentSsid;
  }

  async refreshCurrentSsid(): Promise<string> {
    if (!this.isWifiApiAvailable()) {
      this.currentSsid = '';
      return '';
    }
    try {
      const linked = await wifiManager.getLinkedInfo();
      const ssid = normalizeWifiName(linked?.ssid ?? '');
      this.currentSsid = ssid;
      return ssid;
    } catch (err) {
      hilog.debug(DOMAIN, TAG, `读取当前 Wi-Fi SSID 失败: ${JSON.stringify(err)}`);
      this.currentSsid = '';
      return '';
    }
  }

  setEnabled(enabled: boolean): void {
    const cfg = AppStorage.get<AppConfig>('appConfig') || cardManager.getAppConfig() || new AppConfig();
    cfg.trustedWifiEnabled = enabled;
    AppStorage.setOrCreate('appConfig', cfg);
    AppStorage.set('appConfig', cfg);
    cardManager.setAppConfig(cfg);
    this.syncWatcher();
    if (enabled) {
      this.refreshCurrentSsid().then((ssid: string) => {
        if (ssid && this.getSsids().includes(ssid)) {
          this.onTrustedJoined?.(ssid);
        }
      }).catch(() => {});
    }
  }

  addSsid(raw: string): boolean {
    const clean = normalizeWifiName(raw);
    if (!clean) return false;
    const list = this.getSsids();
    if (list.includes(clean) || list.length >= MAX_TRUSTED_WIFI) return false;
    const next = [...list, clean];
    this.saveSsids(next);
    if (this.isEnabled() && this.currentSsid === clean) {
      this.onTrustedJoined?.(clean);
    }
    return true;
  }

  removeSsid(ssid: string): void {
    const list = this.getSsids().filter((item: string) => item !== ssid);
    this.saveSsids(list);
  }

  private saveSsids(list: string[]): void {
    const cfg = AppStorage.get<AppConfig>('appConfig') || cardManager.getAppConfig() || new AppConfig();
    cfg.trustedWifiSsids = JSON.stringify(list);
    AppStorage.setOrCreate('appConfig', cfg);
    AppStorage.set('appConfig', cfg);
    cardManager.setAppConfig(cfg);
  }

  syncWatcher(): void {
    if (!this.isWifiApiAvailable()) return;
    const shouldWatch = this.isEnabled();
    if (shouldWatch && !this.watching) {
      try {
        wifiManager.on('wifiConnectionChange', this.connectionListener);
        this.watching = true;
        hilog.info(DOMAIN, TAG, '已开启信任 Wi-Fi 监听');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, `注册 Wi-Fi 状态监听失败: ${JSON.stringify(err)}`);
        this.watching = false;
      }
    } else if (!shouldWatch && this.watching) {
      try {
        wifiManager.off('wifiConnectionChange', this.connectionListener);
      } catch (_) {
      }
      this.watching = false;
    }
  }

  destroy(): void {
    if (this.watching) {
      try {
        wifiManager.off('wifiConnectionChange', this.connectionListener);
      } catch (_) {
      }
      this.watching = false;
    }
  }
}

export default new TrustedWifiManager();
