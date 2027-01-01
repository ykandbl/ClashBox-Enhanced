import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xA003;
const TAG = 'VpnHostBinding';
const RECOVERY_WINDOW_MS = 30 * 60 * 1000;
const RECOVERY_BACKOFF_MS: number[] = [2000, 15000, 60000, 300000];

export type VpnHostDisconnectedHandler = (sessionId: number, delayMs: number) => void;

/**
 * 维护 UIAbility 对 ClashVpnAbility 的系统级进程绑定。
 *
 * 作用：
 * 1. 降低 VPN 扩展进程在 memmgr 中的回收优先级（无绑定 500 -> 绑定+保活 300），
 *    避免手机内存紧张时 VPN 扩展先于普通后台应用被回收。
 * 2. 扩展进程意外被杀后 40~70ms 内收到 onDisconnect 推送，按阶梯退避触发自动重连。
 */
export class VpnHostBindingUtil {
  private context?: common.UIAbilityContext;
  private connectionId: number = -1;
  private sessionId: number = 0;
  private bound: boolean = false;
  private intentionalRelease: boolean = false;
  private onDisconnected?: VpnHostDisconnectedHandler;
  private recoveryTimestamps: number[] = [];

  setDisconnectHandler(handler: VpnHostDisconnectedHandler): void {
    this.onDisconnected = handler;
  }

  isBound(): boolean {
    return this.bound && this.connectionId >= 0;
  }

  resetBackoff(): void {
    this.recoveryTimestamps = [];
  }

  bind(context: common.UIAbilityContext, sessionId: number): void {
    if (sessionId <= 0) return;
    if (this.sessionId === sessionId && this.connectionId >= 0) return;

    void this.unbind();
    this.context = context;
    this.sessionId = sessionId;
    this.intentionalRelease = false;

    const want: Want = {
      bundleName: context.applicationInfo.name,
      abilityName: 'ClashVpnAbility',
      parameters: {
        hostBindingOnly: true,
        sessionId: sessionId
      }
    };

    try {
      this.connectionId = context.connectServiceExtensionAbility(want, {
        onConnect: (): void => {
          if (this.sessionId !== sessionId) return;
          this.bound = true;
          hilog.info(DOMAIN, TAG, `已绑定 ClashVpnAbility，oom 降权生效 session=${sessionId}`);
        },
        onDisconnect: (): void => {
          this.handleLost(sessionId, 'onDisconnect');
        },
        onFailed: (code: number): void => {
          hilog.warn(DOMAIN, TAG, `绑定 ClashVpnAbility 失败 code=${code}, session=${sessionId}`);
          this.handleLost(sessionId, `onFailed(${code})`);
        }
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, `connectServiceExtensionAbility 不可用: ${JSON.stringify(err)}`);
      this.connectionId = -1;
      this.bound = false;
    }
  }

  async unbind(): Promise<void> {
    this.intentionalRelease = true;
    const ctx = this.context;
    const connId = this.connectionId;
    this.connectionId = -1;
    this.bound = false;
    this.sessionId = 0;
    if (!ctx || connId < 0) return;
    try {
      await ctx.disconnectServiceExtensionAbility(connId);
      hilog.info(DOMAIN, TAG, `已主动解绑 ClashVpnAbility connId=${connId}`);
    } catch (_) {
      // 目标扩展已退出时无需额外处理
    }
  }

  private handleLost(sessionId: number, reason: string): void {
    if (this.sessionId !== sessionId) return;
    const wasBound = this.bound;
    const intentional = this.intentionalRelease;
    this.connectionId = -1;
    this.bound = false;
    if (!wasBound || intentional) return;

    const now = Date.now();
    this.recoveryTimestamps = this.recoveryTimestamps.filter((ts: number) => now - ts < RECOVERY_WINDOW_MS);
    if (this.recoveryTimestamps.length >= RECOVERY_BACKOFF_MS.length) {
      hilog.warn(DOMAIN, TAG, `30 分钟内已达到自动恢复上限 (${RECOVERY_BACKOFF_MS.length} 次)，暂停后台重拉`);
      return;
    }
    const delayMs = RECOVERY_BACKOFF_MS[this.recoveryTimestamps.length];
    this.recoveryTimestamps.push(now);
    hilog.warn(DOMAIN, TAG, `检测到 VPN 扩展异常断开 reason=${reason}, 将在 ${delayMs}ms 后恢复`);
    this.onDisconnected?.(sessionId, delayMs);
  }
}

export default new VpnHostBindingUtil();
