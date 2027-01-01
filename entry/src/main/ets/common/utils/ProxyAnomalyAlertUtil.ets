import { Context, WantAgent, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xA003;
const TAG = 'ProxyAnomalyAlert';
const ALERT_NOTIFICATION_ID = 48192;
const ALERT_AUTO_CLEAR_MS = 15 * 60 * 1000;

/**
 * 节点异常后台提醒。
 * 复用 ClashViewModel 已有的节点健康探测结果，不额外增加网络轮询。
 * 仅在用户主动开启「节点异常提醒」且已授予通知权限时发送，节点恢复、切节点或断开 VPN 后自动撤回。
 */
export class ProxyAnomalyAlertUtil {
  private alertedNode: string = '';
  private alertActive: boolean = false;
  private autoClearTimer: number = -1;

  async reportAnomaly(context: Context | undefined, nodeName: string, failCount: number): Promise<void> {
    if (!context || failCount < 2) return;
    if (this.alertActive && this.alertedNode === nodeName) return;

    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) return;

      const wantAgentObj: WantAgent = await wantAgent.getWantAgent({
        wants: [
          {
            bundleName: context.applicationInfo.name,
            abilityName: 'EntryAbility'
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: ALERT_NOTIFICATION_ID,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });

      const request: notificationManager.NotificationRequest = {
        id: ALERT_NOTIFICATION_ID,
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        wantAgent: wantAgentObj,
        isFloatingIcon: false,
        tapDismissed: true,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: '代理节点连接异常',
            text: '当前节点连续探测无响应，点击进入 ClashBox 检查或切换节点。'
          }
        }
      };

      await notificationManager.publish(request);
      this.alertActive = true;
      this.alertedNode = nodeName;
      if (this.autoClearTimer !== -1) clearTimeout(this.autoClearTimer);
      this.autoClearTimer = setTimeout(() => {
        this.autoClearTimer = -1;
        void this.clearAlert();
      }, ALERT_AUTO_CLEAR_MS);
      hilog.warn(DOMAIN, TAG, `已发布节点异常提醒 notificationId=${ALERT_NOTIFICATION_ID}`);
    } catch (err) {
      const error = err as BusinessError;
      hilog.warn(DOMAIN, TAG, `发布节点异常提醒失败 code=${error.code}, msg=${error.message}`);
    }
  }

  async clearAlert(): Promise<void> {
    if (this.autoClearTimer !== -1) {
      clearTimeout(this.autoClearTimer);
      this.autoClearTimer = -1;
    }
    const hadAlert = this.alertActive;
    this.alertActive = false;
    this.alertedNode = '';
    if (!hadAlert) return;
    try {
      await notificationManager.cancel(ALERT_NOTIFICATION_ID);
      hilog.info(DOMAIN, TAG, '已撤回节点异常提醒通知');
    } catch (_) {
    }
  }
}

export default new ProxyAnomalyAlertUtil();
