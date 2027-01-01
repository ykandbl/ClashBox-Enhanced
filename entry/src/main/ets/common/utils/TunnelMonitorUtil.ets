import { BusinessError } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xA003;
const TAG = 'TunnelMonitor';
const CONFIRM_DELAY_MS = 1500;
const TUN_IPV4_PREFIX = '172.19.0.';

export type TunnelInspectResult = 'present' | 'other' | 'absent' | 'unknown';

export async function inspectSystemVpnTunnel(): Promise<TunnelInspectResult> {
  try {
    const nets = await connection.getAllNets();
    let sawOtherVpn = false;
    for (const net of nets) {
      const caps = await connection.getNetCapabilities(net);
      if (!caps.bearerTypes.includes(connection.NetBearType.BEARER_VPN)) continue;
      const props = await connection.getConnectionProperties(net);
      const iface = props.interfaceName ?? '';
      const hasOurAddr = (props.linkAddresses ?? []).some((link: connection.LinkAddress): boolean =>
        (link.address?.address ?? '').startsWith(TUN_IPV4_PREFIX)
      );
      if (iface === 'vpn-tun' && hasOurAddr) {
        return 'present';
      }
      sawOtherVpn = true;
    }
    return sawOtherVpn ? 'other' : 'absent';
  } catch (_) {
    return 'unknown';
  }
}

/**
 * 监听系统 BEARER_VPN 网络变化。
 * 仅在本次会话中先亲眼确认过 ClashBox 的 vpn-tun，且间隔 1.5 秒两次核验
 * 隧道确实消失（且未被其他 VPN 接管）时，才触发一次自动恢复。
 */
export class TunnelMonitorUtil {
  private netConn?: connection.NetConnection;
  private active: boolean = false;
  private hasObservedOurTunnel: boolean = false;
  private inspecting: boolean = false;
  private pendingCheck: boolean = false;
  private timer: number = -1;
  private baselineAttempts: number = 0;
  private onVanished?: () => void;

  start(onVanished: () => void): void {
    this.stop();
    this.active = true;
    this.hasObservedOurTunnel = false;
    this.baselineAttempts = 0;
    this.onVanished = onVanished;
    try {
      const conn = connection.createNetConnection({
        netCapabilities: {
          bearerTypes: [connection.NetBearType.BEARER_VPN]
        }
      });
      const trigger = (): void => this.scheduleInspect();
      conn.on('netAvailable', trigger);
      conn.on('netLost', trigger);
      conn.on('netConnectionPropertiesChange', trigger);
      conn.register((err: BusinessError): void => {
        if (!err) {
          this.netConn = conn;
          if (!this.active) {
            this.stop();
            return;
          }
        } else {
          hilog.warn(DOMAIN, TAG, `注册 VPN 隧道监听失败 code=${err.code}`);
        }
        this.scheduleInspect();
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, `初始化 VPN 隧道监听异常: ${JSON.stringify(err)}`);
    }
  }

  stop(): void {
    this.active = false;
    this.hasObservedOurTunnel = false;
    this.inspecting = false;
    this.pendingCheck = false;
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    const conn = this.netConn;
    this.netConn = undefined;
    if (conn) {
      try {
        conn.unregister(() => {});
      } catch (_) {
      }
    }
  }

  private scheduleInspect(): void {
    if (!this.active) return;
    if (this.inspecting) {
      this.pendingCheck = true;
      return;
    }
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.inspecting = true;
    void this.runInspect();
  }

  private async runInspect(priorState?: 'absent' | 'other'): Promise<void> {
    const state = await inspectSystemVpnTunnel();
    this.inspecting = false;
    if (!this.active) return;

    if (state === 'present' && !this.hasObservedOurTunnel) {
      this.hasObservedOurTunnel = true;
      hilog.info(DOMAIN, TAG, '已确认 ClashBox vpn-tun 隧道在线');
    }

    if (this.pendingCheck) {
      this.pendingCheck = false;
      this.scheduleInspect();
      return;
    }

    if (!this.hasObservedOurTunnel) {
      if (this.baselineAttempts < 2) {
        this.baselineAttempts++;
        this.timer = setTimeout(() => {
          this.timer = -1;
          this.scheduleInspect();
        }, CONFIRM_DELAY_MS);
      }
      return;
    }

    if (state === 'present' || state === 'unknown') return;

    if (priorState !== undefined) {
      if (priorState === 'absent' && state === 'absent') {
        hilog.warn(DOMAIN, TAG, '连续两次确认 vpn-tun 已从系统网络消失，通知自动恢复');
        this.hasObservedOurTunnel = false;
        this.onVanished?.();
      } else {
        hilog.info(DOMAIN, TAG, `检测到其他 VPN 接管 (${state})，不抢占重连`);
      }
      return;
    }

    this.timer = setTimeout(() => {
      this.timer = -1;
      if (!this.active) return;
      this.inspecting = true;
      void this.runInspect(state);
    }, CONFIRM_DELAY_MS);
  }
}

export default new TunnelMonitorUtil();
