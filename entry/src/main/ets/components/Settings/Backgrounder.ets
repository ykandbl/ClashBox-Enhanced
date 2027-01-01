import TopBuilder from './TopBuilder'
import { LengthMetrics } from '@kit.ArkUI'
import { BORDER_RADIUS_20 } from '../../common/entity/Constants'
import { AppConfig, UIConfig } from '../../entryability/AppState'
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit'
import { notificationManager } from '@kit.NotificationKit'
import { common } from '@kit.AbilityKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { PageMargin } from '../../common/breakpoint/BreakPoint'
import { Xb_ToastUtil } from 'xb_components'
import ClashViewModel from '../../entryability/ClashViewModel'
import BackgroundDownService from '../../common/utils/BackgroundDownService'
import VpnHostBindingUtil from '../../common/utils/VpnHostBindingUtil'
import TrustedWifiManager from '../../common/utils/TrustedWifiManager'
import ProxyAnomalyAlertUtil from '../../common/utils/ProxyAnomalyAlertUtil'
import { cardManager } from '../../common/utils/CardManageUtil'
import { PipManager } from '../../common/utils/PipManager'

@Component
struct Backgrounder {
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1

  @State notificationEnabled: boolean = false
  @State taskRunning: boolean = false
  @State taskSuspended: boolean = false
  @State taskModeLabel: string = 'dataTransfer 实况窗'
  @State suspendReasonText: string = ''
  @State hostBound: boolean = false
  @State vpnRunning: boolean = false
  @State isPiP: boolean = false
  @State anomalyAlertEnabled: boolean = false
  @State trustedWifiEnabled: boolean = false
  @State trustedSsids: string[] = []
  @State currentWifiSsid: string = ''
  @State wifiInput: string = ''
  @State refreshing: boolean = false

  private context = this.getUIContext().getHostContext()! as common.UIAbilityContext

  aboutToAppear(): void {
    this.isPiP = this.uiConfig.backgroundPiPModel
    this.anomalyAlertEnabled = this.appConfig.proxyAnomalyAlertEnabled === true
    this.trustedWifiEnabled = TrustedWifiManager.isEnabled()
    this.trustedSsids = TrustedWifiManager.getSsids()
    void this.refreshStatus()
  }

  private async refreshStatus(): Promise<void> {
    this.refreshing = true
    this.vpnRunning = ClashViewModel.vpnStarted
    const info = BackgroundDownService.getStatusInfo()
    this.taskRunning = info.running
    this.taskSuspended = info.suspended
    this.taskModeLabel = info.modeLabel
    this.suspendReasonText = info.suspendReasonText
    this.hostBound = VpnHostBindingUtil.isBound()
    this.trustedWifiEnabled = TrustedWifiManager.isEnabled()
    this.trustedSsids = TrustedWifiManager.getSsids()
    try {
      this.notificationEnabled = await notificationManager.isNotificationEnabled()
      this.uiConfig.Enablednotice = this.notificationEnabled
    } catch (_) {
      this.notificationEnabled = false
    }
    try {
      this.currentWifiSsid = await TrustedWifiManager.refreshCurrentSsid()
    } catch (_) {
      this.currentWifiSsid = ''
    } finally {
      this.refreshing = false
    }
  }

  private async enableNotification(): Promise<void> {
    try {
      const enabled = await notificationManager.isNotificationEnabled()
      if (enabled) {
        this.notificationEnabled = true
        this.uiConfig.Enablednotice = true
        Xb_ToastUtil.showToast({ message: '通知权限已开启', duration: 1500 })
        return
      }
      if (!this.uiConfig.isRequestNotification) {
        this.uiConfig.isRequestNotification = true
        await notificationManager.requestEnableNotification(this.context)
        await this.refreshStatus()
        return
      }
      this.openSystemAppSettings()
    } catch (err) {
      const error = err as BusinessError
      hilog.warn(0xFF00, 'Backgrounder', `请求通知权限失败 code=${error.code}, msg=${error.message}`)
      Xb_ToastUtil.showToast({ message: '请前往系统通知设置开启 ClashBox 通知权限', duration: 2200 })
    }
  }

  private async restartKeepaliveTask(): Promise<void> {
    if (!ClashViewModel.vpnStarted) {
      Xb_ToastUtil.showToast({ message: '请先在主页启动代理后再恢复保活', duration: 1800 })
      return
    }
    const ok = await BackgroundDownService.start(this.context)
    await this.refreshStatus()
    Xb_ToastUtil.showToast({
      message: ok ? '后台保活任务已恢复' : '保活启动失败，请确认已开启通知权限',
      duration: 2000
    })
  }

  private togglePiP(enabled: boolean): void {
    this.isPiP = enabled
    this.uiConfig.backgroundPiPModel = enabled
    this.uiConfig.Enablebackgrounder = enabled || this.uiConfig.backgroundDownModel
    try {
      if (enabled && ClashViewModel.vpnStarted) {
        if (deviceInfo.deviceType === 'tablet') {
          PipManager.getInstance().updateContentSize(80, 30)
        }
        PipManager.getInstance().init(this.context)
        PipManager.getInstance().setAutoStart(true)
      } else {
        PipManager.getInstance().setAutoStart(false)
        if (!enabled) {
          PipManager.getInstance().stopPip()
        }
      }
    } catch (err) {
      hilog.warn(0xFF00, 'Backgrounder', `切换画中画保活失败: ${JSON.stringify(err)}`)
    }
    Xb_ToastUtil.showToast({
      message: enabled ? '已开启画中画保活，返回桌面自动挂小窗防杀' : '已关闭画中画保活',
      duration: 2000
    })
  }

  private async toggleAnomalyAlert(enabled: boolean): Promise<void> {
    this.anomalyAlertEnabled = enabled
    this.appConfig.proxyAnomalyAlertEnabled = enabled
    AppStorage.setOrCreate('appConfig', this.appConfig)
    AppStorage.set('appConfig', this.appConfig)
    cardManager.setAppConfig(this.appConfig)
    if (!enabled) {
      await ProxyAnomalyAlertUtil.clearAlert()
      return
    }
    if (!this.notificationEnabled) {
      await this.enableNotification()
    }
  }

  private addTrustedWifi(raw: string): void {
    const ok = TrustedWifiManager.addSsid(raw)
    if (!ok) {
      Xb_ToastUtil.showToast({ message: 'Wi-Fi 名称无效或已存在', duration: 1600 })
      return
    }
    this.trustedSsids = TrustedWifiManager.getSsids()
    this.wifiInput = ''
    Xb_ToastUtil.showToast({ message: `已添加受信任 Wi-Fi：${raw.trim()}`, duration: 1600 })
  }

  private openSystemAppSettings(): void {
    this.context.startAbility({
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'application_info_entry',
      parameters: {
        pushParams: this.context.applicationInfo.name
      }
    }).catch((err: BusinessError) => {
      hilog.error(0xFF00, 'Backgrounder', `跳转系统应用设置失败 code=${err.code}, msg=${err.message}`)
      Xb_ToastUtil.showToast({ message: '请前往系统通知设置开启 ClashBox 权限', duration: 2500 })
    })
  }

  private taskStatusText(): string {
    if (!this.vpnRunning) return '待代理启动后自动运行'
    if (this.taskSuspended) return this.suspendReasonText || '已被系统暂挂'
    return this.taskRunning ? `运行中（${this.taskModeLabel}）` : '未运行（建议点下方恢复）'
  }

  private taskStatusColor(): ResourceColor {
    if (!this.vpnRunning) return $r('sys.color.font_secondary')
    if (this.taskSuspended) return '#D9822B'
    return this.taskRunning ? '#20A464' : '#E84040'
  }

  build() {
    NavDestination() {
      Column() {
        TopBuilder({
          title: '后台保活',
        })

        List({ space: 12 }) {
          // 1. 实时保活与进程防杀状态卡片
          ListItem() {
            Column({ space: 12 }) {
              Row() {
                Text('当前保活状态')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('sys.color.font_primary'))
                Blank()
                Text(this.refreshing ? '刷新中…' : '刷新')
                  .fontSize(13)
                  .fontColor(this.icon_emphasize)
                  .onClick(() => {
                    void this.refreshStatus()
                  })
              }
              .width('100%')

              Row() {
                Text('系统长时任务')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
                Blank()
                Text(this.taskStatusText())
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.taskStatusColor())
              }
              .width('100%')

              Row().height(0.5).backgroundColor($r('app.color.divider')).width('100%')

              Row() {
                Text('VPN 进程防杀绑定')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
                Blank()
                Text(!this.vpnRunning ? '待启动' : (this.hostBound ? '已绑定降权（断连自愈）' : '同步中'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(!this.vpnRunning ? $r('sys.color.font_secondary') : (this.hostBound ? '#20A464' : '#D9822B'))
              }
              .width('100%')

              Row().height(0.5).backgroundColor($r('app.color.divider')).width('100%')

              Row() {
                Text('通知权限（保活必备）')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
                Blank()
                Text(this.notificationEnabled ? '已开启' : '未开启')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.notificationEnabled ? '#20A464' : '#E84040')
              }
              .width('100%')

              if (!this.notificationEnabled || (this.vpnRunning && (!this.taskRunning || this.taskSuspended))) {
                Row({ space: 10 }) {
                  if (!this.notificationEnabled) {
                    Button('开启通知权限')
                      .layoutWeight(1)
                      .height(36)
                      .fontSize(13)
                      .fontColor(Color.White)
                      .backgroundColor(this.icon_emphasize)
                      .onClick(() => {
                        void this.enableNotification()
                      })
                  }
                  if (this.vpnRunning && (!this.taskRunning || this.taskSuspended)) {
                    Button('恢复保活任务')
                      .layoutWeight(1)
                      .height(36)
                      .fontSize(13)
                      .fontColor(this.icon_emphasize)
                      .backgroundColor($r('app.color.settings_container_background'))
                      .onClick(() => {
                        void this.restartKeepaliveTask()
                      })
                  }
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(16)
          }
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)

          // 2. 强保活与异常提醒开关
          ListItem() {
            Column() {
              Row({ space: 12 }) {
                SymbolGlyph($r('sys.symbol.media_center'))
                  .fontSize(22)
                  .fontColor([this.icon_emphasize])
                Column({ space: 3 }) {
                  Text('画中画强保活')
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text('代理运行时切回桌面自动挂起极小画中画，大幅降低系统杀后台概率')
                    .fontSize(12)
                    .lineHeight(17)
                    .fontColor($r('sys.color.font_secondary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.isPiP })
                  .selectedColor(this.icon_emphasize)
                  .onChange((isOn: boolean) => {
                    this.togglePiP(isOn)
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })

              Row().height(0.5).backgroundColor($r('app.color.divider')).margin({ left: 50, right: 16 })

              Row({ space: 12 }) {
                SymbolGlyph($r('sys.symbol.bell'))
                  .fontSize(22)
                  .fontColor([this.icon_emphasize])
                Column({ space: 3 }) {
                  Text('节点异常后台提醒')
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text('当前节点连续检测不可用时发送通知提醒，恢复或切换后自动撤回')
                    .fontSize(12)
                    .lineHeight(17)
                    .fontColor($r('sys.color.font_secondary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.anomalyAlertEnabled })
                  .selectedColor(this.icon_emphasize)
                  .onChange((isOn: boolean) => {
                    void this.toggleAnomalyAlert(isOn)
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            }
          }
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)

          // 3. 信任 Wi-Fi 按需暂停 VPN
          if (TrustedWifiManager.isWifiApiAvailable()) {
            ListItem() {
              Column({ space: 12 }) {
                Row({ space: 12 }) {
                  SymbolGlyph($r('sys.symbol.wifi'))
                    .fontSize(22)
                    .fontColor([this.icon_emphasize])
                  Column({ space: 3 }) {
                    Text('信任 Wi-Fi 自动暂停代理')
                      .fontSize(15.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                    Text('连上家或公司等已部署旁路由的 Wi-Fi 时自动断开本机 VPN')
                      .fontSize(12)
                      .lineHeight(17)
                      .fontColor($r('sys.color.font_secondary'))
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.trustedWifiEnabled })
                    .selectedColor(this.icon_emphasize)
                    .onChange((isOn: boolean) => {
                      this.trustedWifiEnabled = isOn
                      TrustedWifiManager.setEnabled(isOn)
                    })
                }
                .width('100%')

                if (this.trustedWifiEnabled) {
                  Row({ space: 8 }) {
                    Text(this.currentWifiSsid ? `当前 Wi-Fi：${this.currentWifiSsid}` : '当前未连接 Wi-Fi')
                      .fontSize(12.5)
                      .fontColor($r('sys.color.font_secondary'))
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    if (this.currentWifiSsid && !this.trustedSsids.includes(this.currentWifiSsid)) {
                      Button('添加当前 Wi-Fi')
                        .height(30)
                        .fontSize(12)
                        .fontColor(Color.White)
                        .backgroundColor(this.icon_emphasize)
                        .onClick(() => {
                          this.addTrustedWifi(this.currentWifiSsid)
                        })
                    }
                  }
                  .width('100%')

                  Row({ space: 8 }) {
                    TextInput({ text: this.wifiInput, placeholder: '手动输入 Wi-Fi 名称 (SSID)' })
                      .layoutWeight(1)
                      .height(36)
                      .fontSize(13)
                      .backgroundColor($r('app.color.settings_container_background'))
                      .borderRadius(10)
                      .onChange((val: string) => {
                        this.wifiInput = val
                      })
                    Button('添加')
                      .height(36)
                      .fontSize(13)
                      .fontColor(this.icon_emphasize)
                      .backgroundColor($r('app.color.settings_container_background'))
                      .onClick(() => {
                        this.addTrustedWifi(this.wifiInput)
                      })
                  }
                  .width('100%')

                  if (this.trustedSsids.length > 0) {
                    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                      ForEach(this.trustedSsids, (ssid: string) => {
                        Row({ space: 6 }) {
                          Text(ssid)
                            .fontSize(12.5)
                            .fontColor($r('sys.color.font_primary'))
                          Text('×')
                            .fontSize(14)
                            .fontWeight(FontWeight.Bold)
                            .fontColor($r('sys.color.font_secondary'))
                            .onClick(() => {
                              TrustedWifiManager.removeSsid(ssid)
                              this.trustedSsids = TrustedWifiManager.getSsids()
                            })
                        }
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .backgroundColor($r('app.color.settings_container_background'))
                        .borderRadius(12)
                      }, (ssid: string) => ssid)
                    }
                    .width('100%')
                  }
                }
              }
              .width('100%')
              .padding(16)
            }
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
          }

          // 4. 简明防杀后台建议
          ListItem() {
            Column({ space: 6 }) {
              Text('防杀后台建议')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text('1. 保持本应用通知权限开启，系统才会保留代理长时保活实况窗并联动降低 VPN 进程被杀优先级。\n2. 在最近任务页下拉卡片给 ClashBox 上锁；若仍频繁掉后台，开启上方「画中画强保活」。')
                .fontSize(12.5)
                .lineHeight(20)
                .fontColor($r('sys.color.font_secondary'))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 8, right: 8, top: 2, bottom: 16 })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .contentEndOffset(72)
        .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

export default Backgrounder
