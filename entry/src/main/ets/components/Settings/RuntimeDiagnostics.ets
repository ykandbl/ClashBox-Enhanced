import { UIConfig, AppState, AppConfig } from '../../entryability/AppState'
import ClashViewModel from '../../entryability/ClashViewModel'
import BackgroundDownService from '../../common/utils/BackgroundDownService'
import { PageMargin } from '../../common/breakpoint/BreakPoint'
import TopBuilder from './TopBuilder'
import { picker, fileUri } from '@kit.CoreFileKit'
import { pasteboard } from '@kit.BasicServicesKit'
import fs from '@ohos.file.fs'
import { ClashConfig } from 'proxy_core'
import {
  buildRedactedDiagnostics,
  DiagnosticNetworkSummary,
  DiagnosticProbeItem,
  DiagnosticProfileSnapshot
} from '../../common/utils/RuntimeDiagnosticsService'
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

  @State vpnRunning: boolean = false
  @State continuousTaskRunning: boolean = false
  @State coreReady: boolean = false
  @State refreshing: boolean = false
  @State exporting: boolean = false
  @State copying: boolean = false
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
    this.continuousTaskRunning = BackgroundDownService.isContinuousTaskRunning()
    this.coreReady = ClashViewModel.isVpnRuntimeHealthy()
    this.configHealth = this.evaluateConfigHealth()
    this.physicalNet = ClashViewModel.getPhysicalNetworkSnapshot()
    void ClashViewModel.probePhysicalNetworkSnapshot().then((snapshot: PhysicalNetworkSnapshot): void => {
      this.physicalNet = snapshot
    })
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

  private async buildDiagnosticsPayload(): Promise<string> {
    const profiles = await ClashViewModel.getProfiles()
    const snapshots: DiagnosticProfileSnapshot[] = profiles.map((profile): DiagnosticProfileSnapshot => ({
      id: profile.id,
      subscriptionState: profile.subscriptionState,
      subscriptionFormat: profile.subscriptionFormat,
      subscriptionNodeCount: profile.subscriptionNodeCount,
      lastGoodContentId: profile.lastGoodContentId,
      subscriptionPendingRepair: profile.subscriptionPendingRepair,
      subscriptionRetryAt: profile.subscriptionRetryAt,
      coreLoadState: profile.coreLoadState,
      coreLoadedContentId: profile.coreLoadedContentId,
      coreLoadedAt: profile.coreLoadedAt,
      lastError: profile.subscriptionError
    }))
    const health = this.evaluateConfigHealth()
    const networkSummary: DiagnosticNetworkSummary = {
      iface: this.physicalNet.iface || 'unknown',
      bearer: this.physicalNet.bearer || 'unknown',
      dnsCount: this.physicalNet.dnsServers.length,
      tunIpv4: health.tunIpv4,
      fakeIpRange: health.fakeIpRange,
      configHealthOk: health.ok,
      configIssues: health.issues.map((issue): string => issue.code)
    }
    const probes: DiagnosticProbeItem[] = this.probeResults.map((item): DiagnosticProbeItem => ({
      name: item.name,
      quality: item.quality,
      latencyMs: item.latency,
      statusCode: item.statusCode
    }))
    return buildRedactedDiagnostics({
      generatedAt: new Date().toISOString(),
      appVersion: AppState.versionName,
      coreVersion: AppState.coreVersion,
      vpnRunning: this.vpnRunning,
      tunHealthy: this.coreReady,
      backgroundTaskRunning: this.continuousTaskRunning,
      offlineRecordCount: ClashViewModel.socketProxy.offlineTime.length,
      profiles: snapshots,
      recentErrors: snapshots.map((item) => item.lastError).filter((item) => !!item),
      networkSummary: networkSummary,
      connectivityProbes: probes.length > 0 ? probes : undefined
    })
  }

  async copyDiagnostics(): Promise<void> {
    if (this.copying) return
    this.copying = true
    try {
      const payload = await this.buildDiagnosticsPayload()
      const clipData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, payload)
      await pasteboard.getSystemPasteboard().setData(clipData)
      this.getUIContext().getPromptAction().showToast({ message: '已复制脱敏诊断摘要到剪贴板' })
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({
        message: `复制失败：${(error as Error).message}`
      })
    } finally {
      this.copying = false
    }
  }

  async exportDiagnostics(): Promise<void> {
    if (this.exporting) return
    this.exporting = true
    try {
      const payload = await this.buildDiagnosticsPayload()
      const context = this.getUIContext().getHostContext()!
      const filePicker = new picker.DocumentViewPicker(context)
      const options = new picker.DocumentSaveOptions()
      options.newFileNames = [`clashbox_diagnostics_${Date.now()}.json`]
      options.fileSuffixChoices = ["'JSON|.json'"]
      options.pickerMode = picker.DocumentPickerMode.DOWNLOAD
      const result = await filePicker.save(options)
      const path = new fileUri.FileUri(result[0] + `/clashbox_diagnostics_${Date.now()}.json`).path
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
      try {
        fs.writeSync(file.fd, payload)
        fs.fsyncSync(file.fd)
      } finally {
        fs.closeSync(file.fd)
      }
      this.getUIContext().getPromptAction().showToast({ message: '脱敏诊断包已导出' })
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: `诊断包导出失败：${(error as Error).message}` })
    } finally {
      this.exporting = false
    }
  }

  @Builder
  StatusRow(title: ResourceStr, value: ResourceStr, color: ResourceColor) {
    Row() {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
        Text(value)
          .fontSize(14)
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
    .constraintSize({ minHeight: 58 })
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

  build() {
    NavDestination() {
      TopBuilder({
        title: $r('app.string.runtime_diagnostics'),
        pathStack: this.SettingsPageInfos
      })
      List({ space: 10 }) {
        ListItem() {
          Row() {
            Text($r('app.string.runtime_status_title'))
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
            Blank()
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(24)
              .fontColor([this.icon_emphasize])
              .rotate({ angle: this.refreshing ? 360 : 0 })
              .animation({ duration: 500, curve: Curve.Ease })
              .onClick(() => this.refresh())
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 8 })
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        ListItem() {
          Row({ space: 10 }) {
            Button(this.copying ? '复制中…' : '复制诊断摘要')
              .layoutWeight(1)
              .backgroundColor(this.icon_emphasize)
              .fontColor(Color.White)
              .onClick(() => this.copyDiagnostics())
            Button(this.exporting ? '导出中…' : '导出诊断包')
              .layoutWeight(1)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .fontColor($r('sys.color.font_primary'))
              .onClick(() => this.exportDiagnostics())
          }
          .width('100%')
          .padding(10)
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        ListItem() {
          Column() {
            this.StatusRow(
              $r('app.string.runtime_vpn_tunnel'),
              this.vpnRunning ? $r('app.string.runtime_running') : $r('app.string.runtime_stopped'),
              this.vpnRunning ? '#20A464' : $r('sys.color.font_secondary'))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              $r('app.string.runtime_background_task'),
              this.continuousTaskRunning ? $r('app.string.runtime_normal') :
                (this.vpnRunning ? $r('app.string.runtime_abnormal') : $r('app.string.runtime_follow_vpn')),
              this.continuousTaskRunning ? '#20A464' :
                (this.vpnRunning ? '#E84040' : $r('sys.color.font_secondary')))
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow(
              $r('app.string.runtime_core_rpc'),
              this.coreReady ? $r('app.string.runtime_normal') : $r('app.string.runtime_not_ready'),
              this.coreReady ? '#20A464' : '#E6A12A')
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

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

        ListItem() {
          Column({ space: 8 }) {
            Row() {
              Column({ space: 2 }) {
                Text('一键连通性体检')
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                Text(this.probeResults.length > 0
                  ? PlatformConnectivityService.overallSummary(this.probeResults)
                  : '快速检测常用海外服务可达性与延迟')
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

        ListItem() {
          Column() {
            Row() {
              Column({ space: 4 }) {
                Text('节点自动接管')
                  .fontSize(16)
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

        ListItem() {
          Column() {
            this.StatusRow($r('app.string.runtime_architecture'),
              $r('app.string.runtime_architecture_foreground'), this.icon_emphasize)
            Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')
            this.StatusRow($r('app.string.Kernel_Version'), AppState.coreVersion,
              $r('sys.color.font_secondary'))
          }
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(20)

        ListItem() {
          Row() {
            Column({ space: 3 }) {
              Text($r('app.string.runtime_disconnect_record'))
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
              Text(`${ClashViewModel.socketProxy.offlineTime.length}`)
                .fontSize(14)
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
            .fontSize(14)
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
