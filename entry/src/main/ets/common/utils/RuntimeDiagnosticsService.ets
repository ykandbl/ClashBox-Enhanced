import { CrashRecordSummary } from './CrashHistoryUtil'

export interface DiagnosticProfileSnapshot {
  id: string
  subscriptionState: string
  subscriptionFormat: string
  subscriptionNodeCount: number
  lastGoodContentId: string
  subscriptionPendingRepair: boolean
  subscriptionRetryAt: number
  coreLoadState: string
  coreLoadedContentId: string
  coreLoadedAt: number
  lastError: string
}

export interface DiagnosticNetworkSummary {
  iface: string
  bearer: string
  dnsCount: number
  tunIpv4: string
  fakeIpRange: string
  configHealthOk: boolean
  configIssues: string[]
}

export interface DiagnosticProbeItem {
  name: string
  quality: string
  latencyMs: number
  statusCode: number
}

export interface DiagnosticDeviceInfo {
  marketName: string
  productModel: string
  deviceType: string
  osFullName: string
  displayVersion: string
  sdkApiVersion: number
  widthBp: number
  heightBp: number
  windowWidthVp: number
  windowHeightVp: number
  isFreeWindowMode: boolean
  immersiveMaterialReady: boolean
}

export interface DiagnosticKeepAliveSummary {
  systemTunnelState: string
  hostBound: boolean
  taskMode: string
  taskRunning: boolean
  taskSuspended: boolean
  suspendReason: string
  notificationEnabled: boolean
  pipEnabled: boolean
  trustedWifiEnabled: boolean
  trustedWifiCount: number
  anomalyAlertEnabled: boolean
}

export interface DiagnosticRuntimeDetails {
  coreSha256: string
  coreBuiltAt: string
  proxyMode: string
  mixedPort: number
  ipv6Enabled: boolean
  dnsOverrideEnabled: boolean
  allowLan: boolean
  autoFailoverEnabled: boolean
  autoFailoverState: string
  autoFailoverFailures: number
  activeProfileId: string
  jsOverrideEnabled: boolean
  jsOverrideLastError: string
  enabledRuleTemplateCount: number
  activeConnectionsCount: number
  offlineTimestamps: string[]
}

export interface DiagnosticSnapshot {
  generatedAt: string
  appVersion: string
  appVersionCode?: number
  coreVersion: string
  vpnRunning: boolean
  tunHealthy: boolean
  backgroundTaskRunning: boolean
  offlineRecordCount: number
  profiles: DiagnosticProfileSnapshot[]
  recentErrors: string[]
  networkSummary?: DiagnosticNetworkSummary
  connectivityProbes?: DiagnosticProbeItem[]
  deviceInfo?: DiagnosticDeviceInfo
  keepAliveSummary?: DiagnosticKeepAliveSummary
  runtimeDetails?: DiagnosticRuntimeDetails
  crashRecords?: CrashRecordSummary[]
}

interface RedactedDiagnosticPackage {
  schema: string
  generatedAt: string
  appVersion: string
  appVersionCode?: number
  coreVersion: string
  vpnRunning: boolean
  tunHealthy: boolean
  backgroundTaskRunning: boolean
  offlineRecordCount: number
  deviceInfo?: DiagnosticDeviceInfo
  keepAliveSummary?: DiagnosticKeepAliveSummary
  runtimeDetails?: DiagnosticRuntimeDetails
  networkSummary?: DiagnosticNetworkSummary
  connectivityProbes?: DiagnosticProbeItem[]
  profiles: DiagnosticProfileSnapshot[]
  recentErrors: string[]
  crashRecords?: CrashRecordSummary[]
}

function redact(value: string): string {
  return value
    .replace(/https?:\/\/[^\s)]+/gi, '[redacted-url]')
    .replace(/(authorization|token|password|secret|cookie)\s*[:=]\s*[^,;\s]+/gi, '$1=[redacted]')
    .replace(/[A-Za-z0-9+/=_-]{48,}/g, '[redacted-value]')
    .slice(0, 240)
}

function redactLong(value: string, maxLen: number = 800): string {
  return value
    .replace(/https?:\/\/[^\s)]+/gi, '[redacted-url]')
    .replace(/(authorization|token|password|secret|cookie)\s*[:=]\s*[^,;\s]+/gi, '$1=[redacted]')
    .replace(/[A-Za-z0-9+/=_-]{64,}/g, '[redacted-value]')
    .slice(0, maxLen)
}

/**
 * 构建脱敏后的 JSON 诊断报告。
 * 刻意只包含机型/系统版本/保活/网络健康/崩溃堆栈等排障元数据，
 * 绝不导出订阅 URL、节点密钥、Wi-Fi 名称、账号或明文配置文件。
 */
export function buildRedactedDiagnostics(snapshot: DiagnosticSnapshot): string {
  const profiles: DiagnosticProfileSnapshot[] = snapshot.profiles.map(
    (profile: DiagnosticProfileSnapshot): DiagnosticProfileSnapshot => ({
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
      lastError: redact(profile.lastError)
    }))

  const safeRuntime: DiagnosticRuntimeDetails | undefined = snapshot.runtimeDetails ? {
    coreSha256: snapshot.runtimeDetails.coreSha256,
    coreBuiltAt: snapshot.runtimeDetails.coreBuiltAt,
    proxyMode: snapshot.runtimeDetails.proxyMode,
    mixedPort: snapshot.runtimeDetails.mixedPort,
    ipv6Enabled: snapshot.runtimeDetails.ipv6Enabled,
    dnsOverrideEnabled: snapshot.runtimeDetails.dnsOverrideEnabled,
    allowLan: snapshot.runtimeDetails.allowLan,
    autoFailoverEnabled: snapshot.runtimeDetails.autoFailoverEnabled,
    autoFailoverState: snapshot.runtimeDetails.autoFailoverState,
    autoFailoverFailures: snapshot.runtimeDetails.autoFailoverFailures,
    activeProfileId: snapshot.runtimeDetails.activeProfileId,
    jsOverrideEnabled: snapshot.runtimeDetails.jsOverrideEnabled,
    jsOverrideLastError: redact(snapshot.runtimeDetails.jsOverrideLastError ?? ''),
    enabledRuleTemplateCount: snapshot.runtimeDetails.enabledRuleTemplateCount,
    activeConnectionsCount: snapshot.runtimeDetails.activeConnectionsCount,
    offlineTimestamps: snapshot.runtimeDetails.offlineTimestamps
  } : undefined

  const safeCrashes: CrashRecordSummary[] | undefined = snapshot.crashRecords
    ? snapshot.crashRecords.map((item: CrashRecordSummary): CrashRecordSummary => ({
      timestamp: item.timestamp,
      eventName: item.eventName,
      crashType: item.crashType,
      exceptionName: item.exceptionName,
      exceptionMessage: redact(item.exceptionMessage ?? ''),
      stackPreview: redactLong(item.stackPreview ?? '', 800)
    }))
    : undefined

  const safe: RedactedDiagnosticPackage = {
    schema: 'clashbox-diagnostics/v2',
    generatedAt: snapshot.generatedAt,
    appVersion: snapshot.appVersion,
    appVersionCode: snapshot.appVersionCode,
    coreVersion: snapshot.coreVersion,
    vpnRunning: snapshot.vpnRunning,
    tunHealthy: snapshot.tunHealthy,
    backgroundTaskRunning: snapshot.backgroundTaskRunning,
    offlineRecordCount: snapshot.offlineRecordCount,
    deviceInfo: snapshot.deviceInfo,
    keepAliveSummary: snapshot.keepAliveSummary,
    runtimeDetails: safeRuntime,
    networkSummary: snapshot.networkSummary,
    connectivityProbes: snapshot.connectivityProbes,
    profiles: profiles,
    recentErrors: snapshot.recentErrors.map((value: string) => redact(value)).filter((value: string) => value.length > 0),
    crashRecords: safeCrashes
  }
  return JSON.stringify(safe, null, 2)
}
