import { VpnExtensionAbility } from '@kit.NetworkKit';
import { AbilityConstant, EnvironmentCallback, Want } from '@kit.AbilityKit';
import { rpc } from '@kit.IPCKit';
import { FlClashVpnService, SocketStubService } from 'proxy_core';
import { ClashCore } from './AppState';
import fs from '@ohos.file.fs';
import { writeFile } from 'proxy_core/src/main/ets/fileUtils';
import util from '@ohos.util';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'VpnAbilityLifecycle';
const DOMAIN = 0xA003;

/**
 * 轻量级 Binder 占位对象。
 * 仅用于建立 UIAbility -> VpnExtensionAbility 的系统进程绑定关系，
 * 将 VPN 扩展进程的回收优先级从无绑定时的 500 降至与宿主联动档位（400 / 300），
 * 并在扩展异常退出时让主进程第一时间收到 onDisconnect 推送。
 */
class VpnHostBindStub extends rpc.RemoteObject {
  constructor() {
    super('clashbox.vpn.host.binding');
  }
}

export default class ClashVpnAbility extends VpnExtensionAbility {
  clashStubService: SocketStubService | undefined;
  private requestId: number = 0;
  private envCallbackId: number = -1;
  private bindingStub: VpnHostBindStub | undefined;

  constructor() {
    super();
  }

  private registerMemoryPressureCallback(): void {
    try {
      const appCtx = this.context.getApplicationContext();
      const callback: EnvironmentCallback = {
        onConfigurationUpdated: () => {},
        onMemoryLevel: (level: AbilityConstant.MemoryLevel) => {
          if (
            level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_LOW ||
            level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL ||
            level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_LOW ||
            level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_CRITICAL
          ) {
            const trimmed = FlClashVpnService.triggerNativeMemoryTrim(`vpn_mem_level_${level}`);
            hilog.info(DOMAIN, TAG, `VPN 扩展收到内存压力 level=${level}, trimmed=${trimmed}`);
          }
        }
      };
      this.envCallbackId = appCtx.on('environment', callback);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, `注册 VPN 扩展内存回调失败: ${JSON.stringify(err)}`);
    }
  }

  private unregisterMemoryPressureCallback(): void {
    if (this.envCallbackId < 0) return;
    const id = this.envCallbackId;
    this.envCallbackId = -1;
    try {
      this.context.getApplicationContext().off('environment', id);
    } catch (_) {
    }
  }

  async onCreate(want: Want) {
    try {
      // 若扩展进程已退出，此时宿主刚好发起绑定会由系统借绑定 Want 拉起空实例。
      // 不应以此空 Want 启动内核或覆写握手锁。
      if (want.parameters?.['hostBindingOnly'] === true) {
        hilog.info(DOMAIN, TAG, 'onCreate 由绑定保活通道拉起（无活跃会话），跳过内核初始化');
        return;
      }
      this.registerMemoryPressureCallback();
      const core = (want.parameters?.['ClashCore'] as ClashCore) ?? ClashCore.mihomo;
      const requestId = want.parameters?.['requestId'] as number;
      this.requestId = requestId;
      hilog.info(DOMAIN, TAG, `onCreate requestId=${requestId}, core=${core}`);
      if (core == ClashCore.mihomo) {
        console.log('ClashBox', '启用核心 mihomo');
        this.clashStubService = new SocketStubService(this.context);
        await this.clashStubService.startService();
        hilog.info(DOMAIN, TAG, `RPC 服务就绪 requestId=${requestId}`);
        console.log('ClashBox', '启用核心 mihomo 成功');
      } else {
        console.log('ClashBox', '前台模式');
      }
      await this.lockVpn(requestId);
      hilog.info(DOMAIN, TAG, `握手锁写入完成 requestId=${requestId}`);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `onCreate 失败 requestId=${this.requestId}, error=${(e as Error)?.message ?? e}`);
      console.log('ClashBox', `启用VPN失败 ${(e as Error)?.message} ${(e as Error)?.stack}`);
    }
  }

  onConnect(_want: Want): rpc.RemoteObject {
    if (!this.bindingStub) {
      this.bindingStub = new VpnHostBindStub();
    }
    hilog.info(DOMAIN, TAG, `onConnect 宿主进程已绑定 requestId=${this.requestId}`);
    return this.bindingStub;
  }

  onDisconnect(_want: Want): void {
    hilog.info(DOMAIN, TAG, `onDisconnect 宿主进程解绑 requestId=${this.requestId}`);
  }

  async lockVpn(local: number) {
    const lockPath = this.context.filesDir + '/vpn_ipc.lock';
    const encoder = new util.TextEncoder();
    writeFile(lockPath, encoder.encodeInto(local + ''));
  }

  onDestroy() {
    hilog.info(DOMAIN, TAG, `onDestroy requestId=${this.requestId}`);
    console.log('ClashBox', '后台vpn服务(ClashVpnAbility) 退出');
    this.unregisterMemoryPressureCallback();
    this.clashStubService?.stopVpn();
    const lockPath = this.context.filesDir + '/vpn_ipc.lock';
    try {
      // stop/start 交叠时，旧实例不得删除新实例刚写入的握手锁。
      if (fs.readTextSync(lockPath) === `${this.requestId}`) {
        fs.unlinkSync(lockPath);
      }
    } catch (_) {
      // 文件已由主进程清理。
    }
  }
}
