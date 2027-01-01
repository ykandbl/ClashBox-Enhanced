import { Context } from '@kit.AbilityKit'
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit'
import { picker } from '@kit.CoreFileKit'
import { notificationManager } from '@kit.NotificationKit'
import fs from '@ohos.file.fs'
import { ClashConfig, CORE_BUILT_AT, CORE_SHA256, Profile } from 'proxy_core'
import { Xb_ToastUtil } from 'xb_components'
import { Xb_GoToWeb } from 'xb_components/src/main/ets/utils/JumpTo'
import { AppConfig, AppState, UIConfig } from '../../entryability/AppState'
import ClashViewModel from '../../entryability/ClashViewModel'
import BackgroundDownService from './BackgroundDownService'
import VpnHostBindingUtil from './VpnHostBindingUtil'
import { inspectSystemVpnTunnel } from './TunnelMonitorUtil'
import TrustedWifiManager from './TrustedWifiManager'
import CrashHistoryUtil, { CrashRecordSummary } from './CrashHistoryUtil'
import { RuleTemplateService } from './RuleTemplateService'
import { inspectNetworkConfigHealth } from './NetworkSafeguardUtil'
import { PlatformConnectivityResult } from './PlatformConnectivityService'
import {
  buildRedactedDiagnostics,
  DiagnosticDeviceInfo,
  DiagnosticKeepAliveSummary,
  DiagnosticNetworkSummary,
  DiagnosticProbeItem,
  DiagnosticProfileSnapshot,
  DiagnosticRuntimeDetails
} from './RuntimeDiagnosticsService'

export const FEEDBACK_FORM_URL: string =
  'https://scnklm3kk0qh.feishu.cn/share/base/form/shrcnmkF6e80tCnk3rDVJ5gS6Wb'

export async function collectDiagnosticsReport(
  probeResults: PlatformConnectivityResult[] = [],
  maxCrashRecords: number = 10
): Promise<string> {
  const appConfig = AppStorage.get<AppConfig>('appConfig') ?? new AppConfig()
  const uiConfig = AppStorage.get<UIConfig>('uiConfig') ?? new UIConfig()
  const clashConfig = AppStorage.get<ClashConfig>('clashConfig') ?? new ClashConfig()
  const widthBp = AppStorage.get<number>('currentWidthBreakpoint') ?? 1
  const heightBp = AppStorage.get<number>('currentHeightBreakpoint') ?? 0
  const windowWidthVp = AppStorage.get<number>('windowWidth') ?? 0
  const windowHeightVp = AppStorage.get<number>('windowHeight') ?? 0
  const isFreeWindowMode = AppStorage.get<boolean>('isFreeWindowMode') ?? false
  const immersiveMaterialReady = AppStorage.get<boolean>('immersiveMaterialReady') ?? false
  const autoFailoverState = AppStorage.get<string>('autoFailoverState') ?? 'inactive'
  const autoFailoverFailures = AppStorage.get<number>('autoFailoverFailures') ?? 0

  let profiles: Profile[] = await ClashViewModel.getProfiles().catch((): Profile[] => [])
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

  const dns = clashConfig?.dns
  const health = inspectNetworkConfigHealth({
    tunIpv4: '172.19.0.1/30',
    dnsEnable: dns?.enable,
    overrideDns: clashConfig?.overrideDns,
    enhancedMode: dns?.['enhanced-mode'] as string | undefined,
    fakeIpRange: dns?.['fake-ip-range'],
    nameservers: dns?.nameserver ?? [],
    defaultNameservers: dns?.['default-nameserver'] ?? [],
    fallbackNameservers: dns?.fallback ?? []
  })

  const physicalNet = await ClashViewModel.probePhysicalNetworkSnapshot()
    .catch(() => ClashViewModel.getPhysicalNetworkSnapshot())

  const networkSummary: DiagnosticNetworkSummary = {
    iface: physicalNet.iface || 'unknown',
    bearer: physicalNet.bearer || 'unknown',
    dnsCount: physicalNet.dnsServers.length,
    tunIpv4: health.tunIpv4,
    fakeIpRange: health.fakeIpRange,
    configHealthOk: health.ok,
    configIssues: health.issues.map((issue): string => issue.code)
  }

  const probes: DiagnosticProbeItem[] = probeResults.map((item): DiagnosticProbeItem => ({
    name: item.name,
    quality: item.quality,
    latencyMs: item.latency,
    statusCode: item.statusCode
  }))

  const tunnelState = await inspectSystemVpnTunnel()
  let notifOn = false
  try {
    notifOn = await notificationManager.isNotificationEnabled()
  } catch (_) {}

  let activeConnCount = 0
  try {
    const conns = await ClashViewModel.getConnections()
    activeConnCount = conns.length
  } catch (_) {}

  let jsEnabled = false
  let jsErr = ''
  try {
    const jsState = await ClashViewModel.getJsOverride()
    jsEnabled = jsState.enabled === true
    jsErr = jsState.lastError ?? ''
  } catch (_) {}

  const bgInfo = BackgroundDownService.getStatusInfo()
  const devInfo: DiagnosticDeviceInfo = {
    marketName: deviceInfo.marketName || 'unknown',
    productModel: deviceInfo.productModel || 'unknown',
    deviceType: deviceInfo.deviceType || 'unknown',
    osFullName: deviceInfo.osFullName || 'unknown',
    displayVersion: deviceInfo.displayVersion || 'unknown',
    sdkApiVersion: deviceInfo.sdkApiVersion,
    widthBp: widthBp,
    heightBp: heightBp,
    windowWidthVp: Math.round(windowWidthVp),
    windowHeightVp: Math.round(windowHeightVp),
    isFreeWindowMode: isFreeWindowMode,
    immersiveMaterialReady: immersiveMaterialReady
  }

  const keepAliveSummary: DiagnosticKeepAliveSummary = {
    systemTunnelState: tunnelState,
    hostBound: VpnHostBindingUtil.isBound(),
    taskMode: bgInfo.mode,
    taskRunning: bgInfo.running,
    taskSuspended: bgInfo.suspended,
    suspendReason: bgInfo.suspendReasonText,
    notificationEnabled: notifOn,
    pipEnabled: uiConfig.backgroundPiPModel === true,
    trustedWifiEnabled: TrustedWifiManager.isEnabled(),
    trustedWifiCount: TrustedWifiManager.getSsids().length,
    anomalyAlertEnabled: appConfig.proxyAnomalyAlertEnabled === true
  }

  const offlineTimestamps = ClashViewModel.socketProxy.offlineTime
    .slice(-15)
    .map((ts: number): string => new Date(ts).toISOString())

  const runtimeDetails: DiagnosticRuntimeDetails = {
    coreSha256: CORE_SHA256.slice(0, 16),
    coreBuiltAt: CORE_BUILT_AT,
    proxyMode: `${clashConfig?.mode ?? 'rule'}`,
    mixedPort: Number(clashConfig?.['mixed-port'] ?? 7890),
    ipv6Enabled: clashConfig?.ipv6 === true,
    dnsOverrideEnabled: clashConfig?.overrideDns === true,
    allowLan: clashConfig?.['allow-lan'] === true,
    autoFailoverEnabled: appConfig.autoFailoverEnabled !== false,
    autoFailoverState: autoFailoverState,
    autoFailoverFailures: autoFailoverFailures,
    activeProfileId: appConfig.currentProfileId ?? '',
    jsOverrideEnabled: jsEnabled,
    jsOverrideLastError: jsErr,
    enabledRuleTemplateCount: RuleTemplateService.enabledRules().length,
    activeConnectionsCount: activeConnCount,
    offlineTimestamps: offlineTimestamps
  }

  const crashes: CrashRecordSummary[] = CrashHistoryUtil.loadRecords().slice(0, maxCrashRecords)
  const recentErrors: string[] = snapshots.map((item) => item.lastError).filter((item) => !!item)
  if (jsErr) recentErrors.push(`JsOverride: ${jsErr}`)

  return buildRedactedDiagnostics({
    generatedAt: new Date().toISOString(),
    appVersion: AppState.versionName,
    appVersionCode: AppState.versionCode,
    coreVersion: AppState.coreVersion,
    vpnRunning: ClashViewModel.vpnStarted,
    tunHealthy: ClashViewModel.isVpnRuntimeHealthy(),
    backgroundTaskRunning: bgInfo.running,
    offlineRecordCount: ClashViewModel.socketProxy.offlineTime.length,
    profiles: snapshots,
    recentErrors: recentErrors,
    networkSummary: networkSummary,
    connectivityProbes: probes.length > 0 ? probes : undefined,
    deviceInfo: devInfo,
    keepAliveSummary: keepAliveSummary,
    runtimeDetails: runtimeDetails,
    crashRecords: crashes
  })
}

/**
 * 一键反馈问题：自动生成并复制脱敏诊断信息（控制在表单友好长度），随后跳转飞书问题反馈表。
 */
export async function openQuickFeedback(probeResults: PlatformConnectivityResult[] = []): Promise<void> {
  try {
    const payload = await collectDiagnosticsReport(probeResults, 3)
    const clipData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, payload)
    await pasteboard.getSystemPasteboard().setData(clipData)
    Xb_ToastUtil.showToast({
      message: '已自动复制脱敏诊断信息，请在反馈表单中直接粘贴提交',
      duration: 2800
    })
  } catch (_) {
    Xb_ToastUtil.showToast({
      message: '正在打开问题反馈表单…',
      duration: 1800
    })
  }
  Xb_GoToWeb(FEEDBACK_FORM_URL)
}

/**
 * 导出完整脱敏诊断 JSON 文件（供飞书表单上传附件或提交 GitHub Issue）。
 */
export async function exportDiagnosticsFile(
  context: Context,
  probeResults: PlatformConnectivityResult[] = []
): Promise<boolean> {
  const payload = await collectDiagnosticsReport(probeResults, 10)
  const filePicker = new picker.DocumentViewPicker(context)
  const options = new picker.DocumentSaveOptions()
  const fileName = `ClashBox-Diagnostics-${AppState.versionName || 'local'}-${Date.now()}.json`
  options.newFileNames = [fileName]
  options.fileSuffixChoices = ['诊断报告|.json']
  const result = await filePicker.save(options)
  if (!result || result.length === 0 || !result[0]) {
    return false
  }
  const file = fs.openSync(result[0], fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
  try {
    fs.writeSync(file.fd, payload)
    fs.fsyncSync(file.fd)
  } finally {
    fs.closeSync(file.fd)
  }
  return true
}
