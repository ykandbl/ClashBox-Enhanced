import { Context } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { preferences } from '@kit.ArkData'
import { formBindingData, formProvider } from '@kit.FormKit';
import { ClashConfig, IpInfo, Profile } from 'proxy_core';
import { AppConfig } from '../../entryability/AppState';

/** @description 切换代理参数 */
class changeProxyParams {
  profile: Profile;
  g: string;
  p: string;

  constructor(profile: Profile, g: string, p: string) {
    this.profile = profile;
    this.g = g;
    this.p = p;
  }
}

/** 清理在国行鸿蒙字体中会渲染为空白的旗帜字符（如 TW 区域指示符）及首尾空白，避免卡片标题左侧出现多余缩进。 */
export function sanitizeCardNodeName(rawName: string): string {
  return `${rawName ?? ''}`
    .replace(/\uD83C\uDDF9\uD83C\uDDFC/g, '')
    .replace(/^\s+/, '')
    .trim()
}

/**
 * @author: SummerKaze
 * @description: 卡片ID持久化管理
 */
class CardManager {
  private ctx?: Context
  private store?: preferences.Preferences
  private storeName: string = 'cardPreference'
  private formIdKey: string = 'formId'
  private selectedProxyNodeKey: string = 'selectedProxyNode'
  private appConfigKey: string = 'appConfig'
  private clashConfigKey: string = 'clashConfig'
  private vpnDesiredRunningKey: string = 'vpnDesiredRunning'
  private nodeQualityCacheKey: string = 'nodeQualityCache'
  private nodeQualityHistoryKey: string = 'nodeQualityHistoryV1'
  private lastRemoteIpKey: string = 'lastRemoteIp'
  private lastDelayKey: string = 'lastDelay'

  /** @description 初始化 */
  init(context: Context) {
    this.ctx = context
    this.store = preferences.getPreferencesSync(this.ctx, { name: this.storeName })
  }

  /** @description 获取卡片ID列表 */
  getCardIdList() {
    if (this.store) {
      return this.store.getSync(this.formIdKey, []) as string []
    }
    return []
  }

  /** @description 添加卡片ID */
  addCardId(formId: string) {
    if (this.store) {
      const list = this.getCardIdList()
      if (!list.includes(formId)) {
        list.push(formId)
        this.store.putSync(this.formIdKey, list)
        this.store.flushSync()
      }
    }
  }

  /** @description 删除卡片ID */
  delCardId(formId: string) {
    if (this.store) {
      const list = this.getCardIdList()
      const index = list.indexOf(formId)
      if (index > -1) {
        list.splice(index, 1)
        this.store.putSync(this.formIdKey, list)
        this.store.flushSync()
      }
    }
  }

  private updateSingleForm(formId: string, data: formBindingData.FormBindingData): void {
    if (!formId) return
    try {
      const result = formProvider.updateForm(formId, data)
      if (result && typeof result.catch === 'function') {
        result.catch((err: BusinessError) => {
          if (err && (err.code === 16501001 || err.code === 16500100)) {
            this.delCardId(formId)
          }
        })
      }
    } catch (_) {
    }
  }

  private broadcastFormData(payload: Record<string, Object>): void {
    const ids = this.getCardIdList()
    if (ids.length === 0) return
    const data = formBindingData.createFormBindingData(payload)
    ids.forEach((formId: string) => {
      this.updateSingleForm(formId, data)
    })
  }

  /** 向指定卡片推送初始完整状态，避免新添加的桌面卡片一直显示默认占位文案。 */
  pushCardSnapshot(formId: string, proxyEnabled: boolean, currentProxyName: string = '', tips: string = ''): void {
    if (!formId) return
    const cleanName = sanitizeCardNodeName(currentProxyName)
    const savedIp = this.getLastRemoteIp()
    const savedDelay = this.getLastDelay()
    const payload: Record<string, Object> = {
      'proxyEnabled': proxyEnabled,
      'loading': false,
      'tips': tips,
      'delay': savedDelay
    }
    if (cleanName.length > 0) {
      payload['currentProxyName'] = cleanName
    }
    if (savedIp && savedIp.ip) {
      payload['remoteIp'] = savedIp as Object
    }
    const data = formBindingData.createFormBindingData(payload)
    this.updateSingleForm(formId, data)
  }

  getLastRemoteIp(): IpInfo | null {
    if (!this.store) return null
    try {
      const raw = this.store.getSync(this.lastRemoteIpKey, '') as string
      if (!raw) return null
      return JSON.parse(raw) as IpInfo
    } catch (_) {
      return null
    }
  }

  getLastDelay(): number {
    if (!this.store) return 0
    return this.store.getSync(this.lastDelayKey, 0) as number
  }

  /** @description 推送代理状态到所有卡片 */
  pushCartProxyMode(proxyEnabled: boolean, tips: string = '') {
    this.broadcastFormData({
      'proxyEnabled': proxyEnabled,
      'loading': false,
      'tips': tips,
    })
  }

  /** 用户最后一次成功启动/主动停止 VPN 的持久化意图。 */
  getVpnDesiredRunning(): boolean {
    if (this.store) {
      return this.store.getSync(this.vpnDesiredRunningKey, false) as boolean
    }
    return false
  }

  setVpnDesiredRunning(desiredRunning: boolean): void {
    if (!this.store) return
    this.store.putSync(this.vpnDesiredRunningKey, desiredRunning)
    this.store.flushSync()
  }

  /** 节点质量结果不含订阅地址或账号信息，单独持久化并按24小时淘汰。 */
  getNodeQualityCache(): string {
    if (!this.store) return '[]'
    return this.store.getSync(this.nodeQualityCacheKey, '[]') as string
  }

  setNodeQualityCache(cache: string): void {
    if (!this.store) return
    this.store.putSync(this.nodeQualityCacheKey, cache)
    this.store.flushSync()
  }

  getNodeQualityHistory(): string {
    if (!this.store) return '[]'
    return this.store.getSync(this.nodeQualityHistoryKey, '[]') as string
  }

  setNodeQualityHistory(history: string): void {
    if (!this.store) return
    this.store.putSync(this.nodeQualityHistoryKey, history)
    this.store.flushSync()
  }
  
  /** @description 推送loading状态到所有卡片 */
  pushCartLoading(loading: boolean) {
    this.broadcastFormData({ 'loading': loading })
  }

  /** @description 推送IP地址到所有卡片 */
  pushCartProxyIpInfo(remoteIp: IpInfo) {
    if (this.store && remoteIp && remoteIp.ip) {
      try {
        this.store.putSync(this.lastRemoteIpKey, JSON.stringify(remoteIp))
        this.store.flushSync()
      } catch (_) {
      }
    }
    this.broadcastFormData({ 'remoteIp': remoteIp as Object, 'loading': false })
  }

  /** @description 推送当前节点名称到所有卡片 */
  pushCartCurrentProxyName(currentProxyName: string) {
    const cleanName = sanitizeCardNodeName(currentProxyName)
    this.broadcastFormData({ 'currentProxyName': cleanName || currentProxyName })
  }

  /** @description 推送VPN服务运行时间到所有卡片 */
  pushCartVpnServiceTime(proxyStartingDuration: string) {
    this.broadcastFormData({ 'proxyStartingDuration': proxyStartingDuration })
  }

  /** @description 推送主题色到所有卡片 */
  pushCartThemeColor(themeColor: ResourceColor) {
    this.broadcastFormData({ 'themeColor': themeColor as Object })
  }

  /** @description 推送延迟 */
  pushCartDelay(delay: number) {
    if (this.store && Number.isFinite(delay)) {
      this.store.putSync(this.lastDelayKey, delay)
      this.store.flushSync()
    }
    this.broadcastFormData({ 'delay': delay })
  }

  /** @description 获取选中的代理节点信息 */
  getSelectedProxyNode() {
    if (this.store) {
      return this.store.getSync(this.selectedProxyNodeKey, new changeProxyParams(null, '', '')) as changeProxyParams
    }
    return null
  }

  /** @description 存储选中的代理节点信息 */
  setSelectedProxyNode(profile: Profile, g: string, p: string) {
    if (this.store) {
      const newInfo = new changeProxyParams(profile, g, p)
      let proxyNodeInfo = this.getSelectedProxyNode()
      proxyNodeInfo = newInfo
      this.store.putSync(this.selectedProxyNodeKey, proxyNodeInfo)
      this.store.flushSync()
    }
  }

  // 适配层 -> 适配 appConfig 和 clashConfig 持久化的问题
  /** @description 获取App配置 */
  getAppConfig() {
    if (this.store) {
      return this.store.getSync(this.appConfigKey, new AppConfig()) as AppConfig
    }
    return null
  }

  /** @description 存储App配置 */
  setAppConfig(appConfig: AppConfig) {
    if (this.store) {
      let newConfig = new AppConfig()
      newConfig = appConfig
      this.store.putSync(this.appConfigKey, newConfig)
      this.store.flushSync()
    }
  }

  /** @description 获取Clash配置 */
  getClashConfig() {
    if (this.store) {
      return this.store.getSync(this.clashConfigKey, new ClashConfig()) as ClashConfig
    }
    return null
  }

  /** @description 存储Clash配置 */
  setClashConfig(clashConfig: ClashConfig) {
    if (this.store) {
      let newConfig = new ClashConfig()
      newConfig = clashConfig
      this.store.putSync(this.clashConfigKey, newConfig)
      this.store.flushSync()
    }
  }
}

export const cardManager = new CardManager()
