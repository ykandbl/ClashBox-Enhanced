import { UIConfig, AppState, AppConfig } from '../../entryability/AppState'
import ClashViewModel from '../../entryability/ClashViewModel'
import BackgroundDownService from '../../common/utils/BackgroundDownService'
import VpnHostBindingUtil from '../../common/utils/VpnHostBindingUtil'
import { inspectSystemVpnTunnel } from '../../common/utils/TunnelMonitorUtil'
import TrustedWifiManager from '../../common/utils/TrustedWifiManager'
import CrashHistoryUtil, { CrashRecordSummary } from '../../common/utils/CrashHistoryUtil'
import { RuleTemplateService } from '../../common/utils/RuleTemplateService'
import { PageMargin } from '../../common/breakpoint/BreakPoint'
import TopBuilder from './TopBuilder'
import { deviceInfo } from '@kit.BasicServicesKit'
import { notificationManager } from '@kit.NotificationKit'
import { ClashConfig, CORE_SHA256 } from 'proxy_core'
import {
  exportDiagnosticsFile,
  openQuickFeedback
} from '../../common/utils/FeedbackService'
import {
  inspectNetworkConfigHealth,
  NetworkHealthIssue,
  NetworkHealthReport,
  PhysicalNetworkSnapshot
} from '../../common/utils/NetworkSafeguardUtil'
import {
  PlatformConnectivityResult,
  PlatformConnectivityService
} from '../../common/utils/PlatformConnectivityService'

@Component
struct RuntimeDiagnostics {
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('clashConfig') clashConfig: ClashConfig = new ClashConfig()
  @StorageLink('autoFailoverState') autoFailoverState: string = 'inactive'
  @StorageLink('autoFailoverFailures') autoFailoverFailures: number = 0
  @StorageLink('autoFailoverDetail') autoFailoverDetail: string = 'VPN 未连接'
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageProp('windowWidth') windowWidthVp: number = 0
  @StorageProp('windowHeight') windowHeightVp: number = 0
  @StorageProp('isFreeWindowMode') isFreeWindowMode: boolean = false
  @StorageProp('immersiveMaterialReady') immersiveMaterialReady: boolean = false

  @State vpnRunning: boolean = false
  @State systemTunnelState: string = 'unknown'
  @State hostBound: boolean = false
  @State continuousTaskRunning: boolean = false
  @State taskModeLabel: string = 'dataTransfer 实况窗'
  @State taskSuspended: boolean = false
  @State suspendReason: string = ''
  @State notificationEnabled: boolean = false
  @State coreReady: boolean = false
  @State jsOverrideEnabled: boolean = false
  @State jsOverrideError: string = ''
  @State crashCount: number = 0
  @State refreshing: boolean = false
  @State exporting: boolean = false
  @State submittingFeedback: boolean = false
  @State probingConnectivity: boolean = false
  @State probeResults: PlatformConnectivityResult[] = []
  @State physicalNet: PhysicalNetworkSnapshot = {
    iface: '',
    bearer: '',
    ipv4Addresses: [],
    dnsServers: [],
    updatedAt: 0
  }
  @State configHealth: NetworkHealthReport = {
    ok: true,
    tunIpv4: '172.19.0.1/30',
    fakeIpRange: '198.18.0.1/16',
    dnsOverrideEnabled: false,
    tunDnsLoopEntries: [],
    issues: []
  }
  private refreshTimer: number = -1

  private evaluateConfigHealth(): NetworkHealthReport {
    const dns = this.clashConfig?.dns
    return inspectNetworkConfigHealth({
      tunIpv4: '172.19.0.1/30',
      dnsEnable: dns?.enable,
      overrideDns: this.clashConfig?.overrideDns,
      enhancedMode: dns?.['enhanced-mode'] as string | undefined,
      fakeIpRange: dns?.['fake-ip-range'],
      nameservers: dns?.nameserver ?? [],
      defaultNameservers: dns?.['default-nameserver'] ?? [],
      fallbackNameservers: dns?.fallback ?? []
    })
  }

  refresh(): void {
    if (this.refreshing) return
    this.refreshing = true
    this.vpnRunning = ClashViewModel.vpnStarted
    const bgInfo = BackgroundDownService.getStatusInfo()
    this.continuousTaskRunning = bgInfo.running
    this.taskModeLabel = bgInfo.modeLabel
    this.taskSuspended = bgInfo.suspended
    this.suspendReason = bgInfo.suspendReasonText
    this.hostBound = VpnHostBindingUtil.isBound()
    this.coreReady = ClashViewModel.isVpnRuntimeHealthy()
    this.configHealth = this.evaluateConfigHealth()
    this.physicalNet = ClashViewModel.getPhysicalNetworkSnapshot()
    this.crashCount = CrashHistoryUtil.loadRecords().length

    void ClashViewModel.probePhysicalNetworkSnapshot().then((snapshot: PhysicalNetworkSnapshot): void => {
      this.physicalNet = snapshot
    })
    void inspectSystemVpnTunnel().then((state: string): void => {
      this.systemTunnelState = state
    })
    void notificationManager.isNotificationEnabled().then((enabled: boolean): void => {
      this.notificationEnabled = enabled
    }).catch(() => {
      this.notificationEnabled = false
    })
    void ClashViewModel.getJsOverride().then((jsState): void => {
      this.jsOverrideEnabled = jsState.enabled === true
      this.jsOverrideError = jsState.lastError ?? ''
    }).catch(() => {})
    this.refreshing = false
  }

  aboutToAppear(): void {
    this.refresh()
    this.refreshTimer = setInterval(() => this.refresh(), 5000)
  }

  aboutToDisappear(): void {
    if (this.refreshTimer !== -1) clearInterval(this.refreshTimer)
    this.refreshTimer = -1
  }

  private async runConnectivityProbe(): Promise<void> {
    if (this.probingConnectivity) return
    this.probingConnectivity = true
    try {
      const mixedPort = this.clashConfig?.['mixed-port'] ?? 7890
      const results = await PlatformConnectivityService.testQuick(
        this.vpnRunning,
        mixedPort,
        (partial: PlatformConnectivityResult[]): void => {
          this.probeResults = partial.slice()
        }
      )
      this.probeResults = results
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({
        message: `连通性体检失败：${(error as Error).message}`
      })
    } finally {
      this.probingConnectivity = false
    }
  }

  async launchFeedback(): Promise<void> {
    if (this.submittingFeedback) return
    this.submittingFeedback = true
    try {
      await openQuickFeedback(this.probeResults)
    } finally {
      this.submittingFeedback = false
    }
  }

  async exportDiagnostics(): Promise<void> {
    if (this.exporting) return
    this.exporting = true
    try {
      const context = this.getUIContext().getHostContext()!
      const saved = await exportDiagnosticsFile(context, this.probeResults)
      if (saved) {
        this.getUIContext().getPromptAction().showToast({
          message: '脱敏诊断文件已保存，可在反馈表单或 GitHub 上传附件'
        })
      }
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: `诊断文件导出失败：${(error as Error).message}` })
    } finally {
      this.exporting = false
    }
  }

  @Builder
  StatusRow(title: ResourceStr, value: ResourceStr, color: ResourceColor) {
    Row() {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(15.5)
          .fontWeight(FontWeight.Medium)
        Text(value)
          .fontSize(13.5)
          .fontColor(color)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Row()
        .width(10)
        .height(10)
        .borderRadius(10)
        .backgroundColor(color)
        .margin({ left: 8 })
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
  }

  private failoverEnabled(): boolean {
    return this.appConfig.autoFailoverEnabled !== false
  }

  private failoverColor(): ResourceColor {
    if (this.autoFailoverState === 'healthy' || this.autoFailoverState === 'switched' ||
      this.autoFailoverState === 'monitoring') return '#20A464'
    if (this.autoFailoverState === 'warning' || this.autoFailoverState === 'protected' ||
      this.autoFailoverState === 'cooldown' || this.autoFailoverState === 'checking_candidate') return '#E6A12A'
    if (this.autoFailoverState === 'failed' || this.autoFailoverState === 'error' ||
      this.autoFailoverState === 'no_candidate') return '#E84040'
    return $r('sys.color.font_secondary')
  }

  private probeColor(quality: string): ResourceColor {
    if (quality === 'normal') return '#20A464'
    if (quality === 'slow') return '#E6A12A'
    return '#E84040'
  }

  private physicalNetworkText(): string {
    if (!this.physicalNet.iface) return '暂未检测到物理网卡'
    const bearer = this.physicalNet.bearer ? ` · ${this.physicalNet.bearer}` : ''
    return `${this.physicalNet.iface}${bearer}`
  }

  private physicalDnsText(): string {
    if (this.physicalNet.dnsServers.length === 0) return '未读取到物理网卡 DNS'
    return this.physicalNet.dnsServers.join(', ')
  }

  private tunnelLabel(): string {
    if (!this.vpnRunning) return '未启动'
    if (this.systemTunnelState === 'present') return '运行中（系统 vpn-tun 在线）'
    if (this.systemTunnelState === 'other') return '异常（被其他 VPN 接管）'
    if (this.systemTunnelState === 'absent') return '异常（未检测到 vpn-tun）'
    return '运行中'
  }

  private keepAliveLabel(): string {
    if (!this.vpnRunning) return '待代理启动后自动运行'
    if (this.taskSuspended) return this.suspendReason || '已被系统暂挂'
    return this.continuousTaskRunning ? `正常（${this.taskModeLabel}）` : '未运行（请检查通知权限）'
  }

  private deviceSummaryText(): string {
    const model = deviceInfo.marketName || deviceInfo.productModel || '未知设备'
    const form = deviceInfo.deviceType || 'phone'
    return `${model} (${form}) · API ${deviceInfo.sdkApiVersion}`
  }

  private osSummaryText(): string {
    const ver = deviceInfo.displayVersion || deviceInfo.osFullName || 'HarmonyOS'
    const win = this.isFreeWindowMode ? '自由多窗' : `断点 W${this.widthBp}/H${this.heightBp}`
    const mat = this.immersiveMaterialReady ? '沉浸光感已启用' : '兼容降级材质'
    return `${ver} · ${win} · ${mat}`
  }

  build() {
    NavDestination() {
      TopBuilder({
        title: $r('app.string.runtime_diagnostics'),
      })
      List({ space: 10 }) {
        ListItem() {
          Column({ space: 8 }) {
            Row() {
              Column({ space: 2 }) {
                Text($r('app.string.runtime_status_title'))
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                Text('免 GitHub 账号反馈：点「一键反馈问题」自动复制脱敏诊断信息并打开表单，直接粘贴提交即可')
                  .fontSize(11.5)
                  .fontColor($r('sys.color.font_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(22)
                .fontColor([this.icon_emphasize])
                .rotate({ angle: this.refreshing ? 360 : 0 })
                .animation({ duration: 500, curve: Curve.Ease })
                .onClick(() => this.refresh())
            }
            .width('100%')

            Row({ space: 10 }) {
              Button(this.submittingFeedback ? '准备中…' : '一键反馈问题')
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .backgroundColor(this.icon_emphasize)
                .fontColor(Color.White)
                .onClick(() => { void this.launchFeedback() })
              Button(this.exporting ? '导出中…' : '导出诊断文件')
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .fontColor($r('sys.color.font_primary'))
                .onClick(() => { void this.exportDiagnostics() })
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // 设备与系统环境卡片
        ListItem() {
          Column() {
            this.StatusRow('设备与 API 环境', this.deviceSummaryText(), this.icon_emphasize)
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow('系统与界面形态', this.osSummaryText(), $r('sys.color.font_secondary'))
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // VPN、防杀绑定与后台保活状态
        ListItem() {
          Column() {
            this.StatusRow(
              $r('app.string.runtime_vpn_tunnel'),
              this.tunnelLabel(),
              !this.vpnRunning ? $r('sys.color.font_secondary') :
                (this.systemTunnelState === 'absent' || this.systemTunnelState === 'other' ? '#E84040' : '#20A464'))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              'VPN 进程防杀绑定',
              !this.vpnRunning ? '待启动' : (this.hostBound ? '已绑定降权（断连自动恢复）' : '未绑定'),
              !this.vpnRunning ? $r('sys.color.font_secondary') : (this.hostBound ? '#20A464' : '#E6A12A'))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              $r('app.string.runtime_background_task'),
              this.keepAliveLabel(),
              !this.vpnRunning ? $r('sys.color.font_secondary') :
                (this.taskSuspended ? '#E6A12A' : (this.continuousTaskRunning ? '#20A464' : '#E84040')))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              $r('app.string.runtime_core_rpc'),
              this.coreReady ? $r('app.string.runtime_normal') : $r('app.string.runtime_not_ready'),
              this.coreReady ? '#20A464' : '#E6A12A')
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // 网络与配置自检
        ListItem() {
          Column() {
            this.StatusRow(
              '底层物理网络',
              this.physicalNetworkText(),
              this.physicalNet.iface ? '#20A464' : '#E6A12A')
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              '物理网卡 DNS',
              this.physicalDnsText(),
              this.physicalNet.dnsServers.length > 0 ? '#20A464' : $r('sys.color.font_secondary'))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              'TUN / Fake-IP / DNS 自检',
              this.configHealth.ok
                ? `正常（TUN ${this.configHealth.tunIpv4} · Fake-IP ${this.configHealth.fakeIpRange}）`
                : this.configHealth.issues.map((issue): string => issue.title).join('；'),
              this.configHealth.ok ? '#20A464' : '#E84040')
            if (!this.configHealth.ok) {
              ForEach(this.configHealth.issues, (issue: NetworkHealthIssue) => {
                Text(`• ${issue.detail}`)
                  .fontSize(12)
                  .fontColor('#E84040')
                  .width('100%')
                  .padding({ left: 14, right: 14, bottom: 10 })
              }, (issue: NetworkHealthIssue) => issue.code)
            }
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // 一键连通性体检
        ListItem() {
          Column({ space: 8 }) {
            Row() {
              Column({ space: 2 }) {
                Text('一键连通性体检')
                  .fontSize(15.5)
                  .fontWeight(FontWeight.Medium)
                Text(this.probeResults.length > 0
                  ? PlatformConnectivityService.overallSummary(this.probeResults)
                  : '快速检测常用海外服务可达性与延迟（结果自动写入诊断包）')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Button(this.probingConnectivity ? '检测中…' : '开始检测')
                .height(34)
                .fontSize(13)
                .backgroundColor(this.icon_emphasize)
                .fontColor(Color.White)
                .enabled(!this.probingConnectivity)
                .onClick(() => {
                  void this.runConnectivityProbe()
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: this.probeResults.length > 0 ? 4 : 12 })

            if (this.probeResults.length > 0) {
              Column({ space: 6 }) {
                ForEach(this.probeResults, (item: PlatformConnectivityResult) => {
                  Row() {
                    Row()
                      .width(8)
                      .height(8)
                      .borderRadius(4)
                      .backgroundColor(this.probeColor(item.quality))
                      .margin({ right: 8 })
                    Text(item.name)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                    Blank()
                    Text(item.latency > 0 ? `${item.latency} ms` : (item.errorMessage || '连接失败'))
                      .fontSize(13)
                      .fontColor(this.probeColor(item.quality))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: '58%' })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 4, bottom: 4 })
                }, (item: PlatformConnectivityResult) => item.name)
              }
              .padding({ bottom: 10 })
            }
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // 节点自动接管
        ListItem() {
          Column() {
            Row() {
              Column({ space: 4 }) {
                Text('节点自动接管')
                  .fontSize(15.5)
                  .fontWeight(FontWeight.Medium)
                Text('约每分钟主备检查；连续3次失败才切换，人工选择保护2分钟，切换后冷却5分钟')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
                  .maxLines(2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.failoverEnabled() })
                .onChange((enabled: boolean): void => ClashViewModel.setAutoFailoverEnabled(enabled))
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 10 })
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            Row({ space: 8 }) {
              Row()
                .width(10)
                .height(10)
                .borderRadius(10)
                .backgroundColor(this.failoverColor())
              Column({ space: 2 }) {
                Text(this.failoverEnabled() ? `实时状态 · ${this.autoFailoverFailures}/3` : '实时状态 · 已关闭')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.failoverColor())
                Text(this.autoFailoverDetail)
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 12 })
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // 内核、脚本与历史崩溃计数
        ListItem() {
          Column() {
            this.StatusRow($r('app.string.Kernel_Version'),
              `${AppState.coreVersion} (${CORE_SHA256.slice(0, 8)})`,
              $r('sys.color.font_secondary'))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow('JS 覆写脚本',
              this.jsOverrideError ? `异常：${this.jsOverrideError}` : (this.jsOverrideEnabled ? '已启用' : '未启用'),
              this.jsOverrideError ? '#E84040' : (this.jsOverrideEnabled ? '#20A464' : $r('sys.color.font_secondary')))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow('历史崩溃 / 卡死记录',
              this.crashCount > 0 ? `已存档 ${this.crashCount} 条（导出诊断包时自动附带）` : '暂无异常记录',
              this.crashCount > 0 ? '#E6A12A' : '#20A464')
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        // 失联记录入口
        ListItem() {
          Row() {
            Column({ space: 3 }) {
              Text($r('app.string.runtime_disconnect_record'))
                .fontSize(15.5)
                .fontWeight(FontWeight.Medium)
              Text(`${ClashViewModel.socketProxy.offlineTime.length}`)
                .fontSize(13.5)
                .fontColor($r('sys.color.font_secondary'))
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(24)
              .fontColor([$r('sys.color.icon_primary')])
          }
          .width('100%')
          .height(58)
          .padding({ left: 14, right: 14 })
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)
        .onClick(() => this.SettingsPageInfos.pushPathByName('offline-detail', false))

        ListItem() {
          Text($r('app.string.runtime_background_explanation'))
            .fontSize(13)
            .fontColor($r('sys.color.font_secondary'))
            .padding({ left: 8, right: 8, bottom: 20 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: PageMargin(this.widthBp, this.heightBp),
        right: PageMargin(this.widthBp, this.heightBp) })
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

export default RuntimeDiagnostics
