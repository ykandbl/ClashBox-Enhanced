import { connection, http } from '@kit.NetworkKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { common } from '@kit.AbilityKit'
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { Xb_PreferenceUtil } from 'xb_components'
import {
  formatReleaseBodyForDisplay,
  isNewerAppVersion,
  normalizedVersion,
  parseExpandedAssetsHtml,
  parseGithubReleasesAtom,
  parseShieldsDownloadCount,
  RawGithubAsset,
  RawGithubReleaseSummary,
  ReleaseDownloadStats,
  selectPreferredReleaseAsset,
  sumReleaseDownloads
} from './ReleaseUpdateHelpers'

export { isNewerAppVersion } from './ReleaseUpdateHelpers'
export type { ReleaseDownloadStats } from './ReleaseUpdateHelpers'

export const APP_REPOSITORY_URL: string = 'https://github.com/ykandbl/ClashBox-Enhanced'
export const APP_RELEASES_URL: string = `${APP_REPOSITORY_URL}/releases`

const APP_RELEASE_API: string = `${APP_REPOSITORY_URL.replace('github.com/', 'api.github.com/repos/')}/releases/latest`
const APP_RELEASES_LIST_API: string = `${APP_REPOSITORY_URL.replace('github.com/', 'api.github.com/repos/')}/releases?per_page=100`
const APP_RELEASES_ATOM_URL: string = `${APP_REPOSITORY_URL}/releases.atom`
const APP_SHIELDS_DOWNLOADS_URL: string = 'https://img.shields.io/github/downloads/ykandbl/ClashBox-Enhanced/total.json'
const LAST_SUCCESSFUL_CHECK_KEY: string = 'app_update_last_successful_check'
const LAST_PROMPT_TAG_KEY: string = 'app_update_last_prompt_tag'
const LAST_PROMPT_AT_KEY: string = 'app_update_last_prompt_at'
const IGNORED_TAG_KEY: string = 'app_update_ignored_tag'
const AUTO_CHECK_ENABLED_KEY: string = 'app_update_auto_check_enabled'
const DOWNLOAD_STATS_CACHE_KEY: string = 'app_release_download_stats_cache'
const DOWNLOAD_STATS_AT_KEY: string = 'app_release_download_stats_at'
const CHECK_INTERVAL_MS: number = 24 * 60 * 60 * 1000
const PROMPT_INTERVAL_MS: number = 24 * 60 * 60 * 1000
const ATTEMPT_INTERVAL_MS: number = 10 * 60 * 1000
const DOWNLOAD_STATS_CACHE_TTL_MS: number = 30 * 60 * 1000

interface GithubRelease {
  tag_name?: string
  name?: string
  published_at?: string
  html_url?: string
  body?: string
  draft?: boolean
  prerelease?: boolean
  assets?: RawGithubAsset[]
}

export interface AppReleaseInfo {
  currentVersion: string
  latestVersion: string
  isNewer: boolean
  name: string
  publishedAt: string
  releaseUrl: string
  downloadUrl: string
  assetName: string
  assetSize: number
  expectedSha256: string
  body: string
  formattedBody: string
}

export interface ReleaseDownloadProgress {
  downloadedBytes: number
  totalBytes: number
  speedBytesPerSec: number
  percent: number
}

export interface ReleaseDownloadResult {
  savedPath: string
  savedUri: string
  fileName: string
  totalBytes: number
  sha256: string
  sha256Verified: boolean
}

export interface ReleaseDownloadTask {
  promise: Promise<ReleaseDownloadResult>
  cancel: () => void
}

function bytesToHex(bytes: Uint8Array): string {
  const hexChars: string[] = []
  for (let i = 0; i < bytes.length; i++) {
    hexChars.push(bytes[i].toString(16).padStart(2, '0'))
  }
  return hexChars.join('')
}

/** 检查自维护仓库的稳定 Release，并支持经由当前代理流式下载未签名 HAP 到系统下载目录。 */
export default class AppReleaseUpdateService {
  private static checking: boolean = false
  private static lastAttemptAt: number = 0

  static emptyInfo(currentVersion: string = ''): AppReleaseInfo {
    return {
      currentVersion,
      latestVersion: '',
      isNewer: false,
      name: '',
      publishedAt: '',
      releaseUrl: APP_RELEASES_URL,
      downloadUrl: '',
      assetName: '',
      assetSize: 0,
      expectedSha256: '',
      body: '',
      formattedBody: ''
    }
  }

  /** VPN 启动后的自动静默检查：每 24 小时查一次，仅当开启自动检查、存在更新且未被忽略时返回。 */
  static async checkAfterVpnStarted(mixedPort: number, currentVersion: string,
    force: boolean = false): Promise<AppReleaseInfo | null> {
    const now = Date.now()
    if (AppReleaseUpdateService.checking) return null
    if (!force) {
      const autoCheckEnabled = await AppReleaseUpdateService.isAutoCheckEnabled()
      if (!autoCheckEnabled) return null
    }
    if (!force && now - AppReleaseUpdateService.lastAttemptAt < ATTEMPT_INTERVAL_MS) return null
    const lastSuccessfulCheck = await Xb_PreferenceUtil.get<number>(LAST_SUCCESSFUL_CHECK_KEY, 0)
    if (!force && now - lastSuccessfulCheck < CHECK_INTERVAL_MS) return null

    const info = await AppReleaseUpdateService.fetchLatestReleaseInfo(
      true, mixedPort, currentVersion, force)
    if (!info || !info.isNewer) {
      return null
    }
    if (!force) {
      const ignoredTag = await Xb_PreferenceUtil.get<string>(IGNORED_TAG_KEY, '')
      if (ignoredTag === info.latestVersion) return null
      const lastPromptTag = await Xb_PreferenceUtil.get<string>(LAST_PROMPT_TAG_KEY, '')
      const lastPromptAt = await Xb_PreferenceUtil.get<number>(LAST_PROMPT_AT_KEY, 0)
      if (lastPromptTag === info.latestVersion && now - lastPromptAt < PROMPT_INTERVAL_MS) {
        return null
      }
    }
    return info
  }

  /** 手动检查更新（关于 -> 检查更新页）：无论是否已是最新版，都返回最新 Release 信息与完整更新日志。 */
  static async checkManually(useProxy: boolean, mixedPort: number,
    currentVersion: string): Promise<AppReleaseInfo> {
    const info = await AppReleaseUpdateService.fetchLatestReleaseInfo(
      useProxy, mixedPort, currentVersion, true)
    if (!info) {
      throw new Error('未获取到有效 Release 信息')
    }
    return info
  }

  private static async fetchLatestReleaseInfo(
    useProxy: boolean,
    mixedPort: number,
    currentVersion: string,
    force: boolean
  ): Promise<AppReleaseInfo | null> {
    AppReleaseUpdateService.checking = true
    AppReleaseUpdateService.lastAttemptAt = Date.now()
    try {
      const release = await AppReleaseUpdateService.fetchLatest(useProxy, mixedPort)
      await Xb_PreferenceUtil.put(LAST_SUCCESSFUL_CHECK_KEY, Date.now())
      if (release.draft === true || release.prerelease === true || !release.tag_name) return null

      const latestVersion = normalizedVersion(release.tag_name)
      const isNewer = isNewerAppVersion(latestVersion, currentVersion)
      hilog.info(0xC042, 'AppUpdate',
        `自维护版本检查完成 current=${currentVersion} latest=${latestVersion} newer=${isNewer}`)

      const rawBody = `${release.body ?? ''}`.trim()
      const releaseUrl = AppReleaseUpdateService.safeReleaseUrl(release.html_url ?? '')
      const preferred = selectPreferredReleaseAsset(release.assets ?? [], rawBody)
      const formattedBody = formatReleaseBodyForDisplay(rawBody)

      return {
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        isNewer: isNewer,
        name: `${release.name ?? latestVersion}`.trim() || latestVersion,
        publishedAt: `${release.published_at ?? ''}`.trim(),
        releaseUrl: releaseUrl,
        downloadUrl: preferred.downloadUrl,
        assetName: preferred.name,
        assetSize: preferred.size,
        expectedSha256: preferred.sha256,
        body: rawBody.length > 3200 ? `${rawBody.slice(0, 3200)}…` : rawBody,
        formattedBody: formattedBody
      }
    } finally {
      AppReleaseUpdateService.checking = false
    }
  }

  static async markPrompted(version: string): Promise<void> {
    await Xb_PreferenceUtil.put(LAST_PROMPT_TAG_KEY, normalizedVersion(version))
    await Xb_PreferenceUtil.put(LAST_PROMPT_AT_KEY, Date.now())
  }

  static async ignoreVersion(version: string): Promise<void> {
    await Xb_PreferenceUtil.put(IGNORED_TAG_KEY, normalizedVersion(version))
  }

  static async getIgnoredVersion(): Promise<string> {
    return await Xb_PreferenceUtil.get<string>(IGNORED_TAG_KEY, '')
  }

  static async clearIgnoredVersion(): Promise<void> {
    await Xb_PreferenceUtil.put(IGNORED_TAG_KEY, '')
  }

  static async isAutoCheckEnabled(): Promise<boolean> {
    return await Xb_PreferenceUtil.get<boolean>(AUTO_CHECK_ENABLED_KEY, true)
  }

  static async setAutoCheckEnabled(enabled: boolean): Promise<void> {
    await Xb_PreferenceUtil.put(AUTO_CHECK_ENABLED_KEY, enabled)
  }

  /**
   * 获取自维护仓库所有已发布 Release 的真实累计下载量（无需登录或 Token）。
   * 1) 优先直读 GitHub Public Releases API 精确累加全部版本附件下载次数；
   * 2) 代理/NAT 出口 IP 遇 403/429 限流时自动回退直连或 Shields.io 官方公开统计；
   * 3) 本地 30 分钟缓存避免重复请求，离线时展示上次缓存值。
   */
  static async fetchTotalDownloadStats(
    useProxy: boolean,
    mixedPort: number,
    latestTag: string = '',
    forceRefresh: boolean = false
  ): Promise<ReleaseDownloadStats | null> {
    const now = Date.now()
    const cached = await AppReleaseUpdateService.readCachedDownloadStats()
    if (!forceRefresh && cached) {
      const cachedAt = await Xb_PreferenceUtil.get<number>(DOWNLOAD_STATS_AT_KEY, 0)
      if (now - cachedAt < DOWNLOAD_STATS_CACHE_TTL_MS) {
        return cached
      }
    }

    const apiHeaders: Record<string, string> = {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'ClashBox-Enhanced-Update-Checker'
    }
    const attempts: boolean[] = useProxy ? [true, false] : [false]
    for (const viaProxy of attempts) {
      try {
        const text = await AppReleaseUpdateService.fetchText(APP_RELEASES_LIST_API, viaProxy, mixedPort, apiHeaders)
        const parsed = JSON.parse(text) as RawGithubReleaseSummary[]
        if (Array.isArray(parsed)) {
          const stats = sumReleaseDownloads(parsed, latestTag)
          if (stats.totalDownloads > 0) {
            await AppReleaseUpdateService.saveCachedDownloadStats(stats)
            hilog.info(0xC042, 'AppUpdate',
              `GitHub 总下载量获取成功 total=${stats.totalDownloads} latest=${stats.latestReleaseDownloads}`)
            return stats
          }
        }
      } catch (err) {
        hilog.info(0xC042, 'AppUpdate',
          `GitHub Releases 列表接口不可用(proxy=${viaProxy})：${(err as Error)?.message || 'unknown'}`)
      }
    }

    // 兜底：Shields.io 官方公开统计（不受客户端 IP 60 次/小时限制，同样基于 GitHub 真实数据）
    const shieldsHeaders: Record<string, string> = {
      'Accept': 'application/json',
      'User-Agent': 'ClashBox-Enhanced-Update-Checker'
    }
    for (const viaProxy of attempts) {
      try {
        const text = await AppReleaseUpdateService.fetchText(
          APP_SHIELDS_DOWNLOADS_URL, viaProxy, mixedPort, shieldsHeaders)
        const display = parseShieldsDownloadCount(text)
        if (display.length > 0) {
          const stats: ReleaseDownloadStats = {
            totalDownloads: 0,
            latestReleaseDownloads: 0,
            displayText: display,
            isApproximate: true
          }
          await AppReleaseUpdateService.saveCachedDownloadStats(stats)
          hilog.info(0xC042, 'AppUpdate', `通过公开统计兜底获取总下载量 display=${display}`)
          return stats
        }
      } catch (err) {
        hilog.info(0xC042, 'AppUpdate',
          `Shields 公开统计请求失败(proxy=${viaProxy})：${(err as Error)?.message || 'unknown'}`)
      }
    }

    return cached
  }

  private static async readCachedDownloadStats(): Promise<ReleaseDownloadStats | null> {
    try {
      const raw = await Xb_PreferenceUtil.get<string>(DOWNLOAD_STATS_CACHE_KEY, '')
      if (!raw) return null
      const parsed = JSON.parse(raw) as ReleaseDownloadStats
      if (parsed && typeof parsed.displayText === 'string' && parsed.displayText.length > 0) {
        return parsed
      }
      return null
    } catch (_) {
      return null
    }
  }

  private static async saveCachedDownloadStats(stats: ReleaseDownloadStats): Promise<void> {
    try {
      await Xb_PreferenceUtil.put(DOWNLOAD_STATS_CACHE_KEY, JSON.stringify(stats))
      await Xb_PreferenceUtil.put(DOWNLOAD_STATS_AT_KEY, Date.now())
    } catch (_) {}
  }

  /**
   * 流式下载未签名 HAP 到系统「下载」目录（应用专属下载文件夹），
   * 边下边算 SHA-256，完成后校验完整性并原子重命名。
   */
  static startDownload(
    context: common.Context,
    releaseInfo: AppReleaseInfo,
    useProxy: boolean,
    mixedPort: number,
    onProgress?: (progress: ReleaseDownloadProgress) => void
  ): ReleaseDownloadTask {
    let cancelled = false
    let activeRequest: http.HttpRequest | null = null

    const cancel = (): void => {
      cancelled = true
      if (activeRequest) {
        try {
          activeRequest.destroy()
        } catch (_) {}
      }
    }

    const promise = (async (): Promise<ReleaseDownloadResult> => {
      if (!releaseInfo.downloadUrl) {
        throw new Error('当前 Release 暂无可下载的安装包链接')
      }
      const fileName = releaseInfo.assetName || `ClashBox-Enhanced-${releaseInfo.latestVersion}-unsigned.hap`

      // 1. 获取系统「下载」目录下的应用专属路径（无需申请敏感权限）
      const filePicker = new picker.DocumentViewPicker(context)
      const saveOptions = new picker.DocumentSaveOptions()
      saveOptions.pickerMode = picker.DocumentPickerMode.DOWNLOAD
      const uris = await filePicker.save(saveOptions)
      if (!uris || uris.length === 0) {
        throw new Error('未获取到系统下载目录权限')
      }
      const baseUri = uris[0].endsWith('/') ? uris[0].slice(0, -1) : uris[0]
      const finalUri = `${baseUri}/${fileName}`
      const partUri = `${baseUri}/${fileName}.part`
      const finalPath = new fileUri.FileUri(finalUri).path
      const partPath = new fileUri.FileUri(partUri).path

      // 2. 打开 .part 文件和流式 SHA-256 摘要器
      const md = cryptoFramework.createMd('SHA256')
      const file = fs.openSync(partPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
      const httpRequest = http.createHttp()
      activeRequest = httpRequest

      let downloadedBytes = 0
      let totalBytes = releaseInfo.assetSize > 0 ? releaseInfo.assetSize : 0
      let writeErrorMessage = ''
      let lastReportAt = 0
      let lastReportBytes = 0
      const startedAt = Date.now()

      const emitProgress = (forceEmit: boolean = false): void => {
        if (!onProgress) return
        const now = Date.now()
        if (!forceEmit && now - lastReportAt < 200) return
        const deltaMs = Math.max(1, now - (lastReportAt > 0 ? lastReportAt : startedAt))
        const deltaBytes = downloadedBytes - lastReportBytes
        const speedBytesPerSec = deltaBytes > 0 ? (deltaBytes * 1000) / deltaMs : 0
        lastReportAt = now
        lastReportBytes = downloadedBytes
        const percent = totalBytes > 0
          ? Math.min(100, Math.floor((downloadedBytes * 100) / totalBytes))
          : 0
        onProgress({ downloadedBytes, totalBytes, speedBytesPerSec, percent })
      }

      try {
        httpRequest.on('headersReceive', (headers: Object): void => {
          const map = headers as Record<string, string>
          const rawLength = map['content-length'] ?? map['Content-Length'] ?? ''
          const parsed = Number(rawLength)
          if (Number.isFinite(parsed) && parsed > 0 && (releaseInfo.assetSize <= 0 || parsed >= 1024)) {
            totalBytes = parsed
          }
        })

        httpRequest.on('dataReceive', (chunk: ArrayBuffer): void => {
          if (cancelled || writeErrorMessage.length > 0) return
          try {
            if (chunk.byteLength > 0) {
              fs.writeSync(file.fd, chunk)
              md.updateSync({ data: new Uint8Array(chunk) })
              downloadedBytes += chunk.byteLength
              emitProgress(false)
            }
          } catch (err) {
            const msg = (err as Error)?.message
            writeErrorMessage = msg && msg.length > 0 ? msg : '写入下载文件失败'
            try { httpRequest.destroy() } catch (_) {}
          }
        })

        const requestOptions: http.HttpRequestOptions = {
          method: http.RequestMethod.GET,
          header: {
            'User-Agent': 'ClashBox-Enhanced-Update-Downloader',
            'Accept': 'application/octet-stream'
          },
          connectTimeout: 15000,
          readTimeout: 60000,
          usingCache: false,
          expectDataType: http.HttpDataType.ARRAY_BUFFER
        }
        if (useProxy) {
          requestOptions.usingProxy = AppReleaseUpdateService.httpProxy(mixedPort)
        }

        const statusCode = await httpRequest.requestInStream(releaseInfo.downloadUrl, requestOptions)
        if (cancelled) {
          throw new Error('已取消下载')
        }
        if (writeErrorMessage.length > 0) {
          throw new Error(writeErrorMessage)
        }
        if (statusCode < 200 || statusCode >= 300) {
          throw new Error(`下载失败（HTTP ${statusCode}）`)
        }
        if (downloadedBytes <= 0) {
          throw new Error('下载内容为空，请检查网络或代理状态')
        }

        fs.fsyncSync(file.fd)
        fs.closeSync(file.fd)

        const digestBlob = md.digestSync()
        const actualSha256 = bytesToHex(digestBlob.data)
        const hasExpected = releaseInfo.expectedSha256.length === 64
        if (hasExpected && actualSha256 !== releaseInfo.expectedSha256.toLowerCase()) {
          try { fs.unlinkSync(partPath) } catch (_) {}
          throw new Error('安装包 SHA-256 校验不一致，已自动清理损坏文件')
        }

        if (fs.accessSync(finalPath)) {
          try { fs.unlinkSync(finalPath) } catch (_) {}
        }
        fs.renameSync(partPath, finalPath)
        emitProgress(true)

        hilog.info(0xC042, 'AppUpdate',
          `安装包下载完成 file=${fileName} bytes=${downloadedBytes} sha256Verified=${hasExpected}`)

        return {
          savedPath: finalPath,
          savedUri: finalUri,
          fileName: fileName,
          totalBytes: downloadedBytes,
          sha256: actualSha256,
          sha256Verified: hasExpected
        }
      } catch (err) {
        try { fs.closeSync(file.fd) } catch (_) {}
        try {
          if (fs.accessSync(partPath)) fs.unlinkSync(partPath)
        } catch (_) {}
        if (cancelled) {
          throw new Error('已取消下载')
        }
        const errMsg = (err as Error)?.message
        throw new Error(errMsg && errMsg.length > 0 ? errMsg : '下载失败')
      } finally {
        activeRequest = null
        try {
          httpRequest.off('headersReceive')
          httpRequest.off('dataReceive')
          httpRequest.destroy()
        } catch (_) {}
      }
    })()

    return { promise, cancel }
  }

  private static async fetchLatest(useProxy: boolean, mixedPort: number): Promise<GithubRelease> {
    try {
      return await AppReleaseUpdateService.fetchLatestFromApi(useProxy, mixedPort)
    } catch (apiErr) {
      const apiMsg = (apiErr as Error)?.message || ''
      hilog.info(0xC042, 'AppUpdate',
        `GitHub API 不可用（${apiMsg}），自动切换 releases.atom 公开订阅兜底`)
      try {
        return await AppReleaseUpdateService.fetchLatestFromAtom(useProxy, mixedPort)
      } catch (atomErr) {
        if (useProxy) {
          try {
            return await AppReleaseUpdateService.fetchLatestFromAtom(false, mixedPort)
          } catch (_) {}
        }
        const atomMsg = (atomErr as Error)?.message || ''
        throw new Error(apiMsg.length > 0 ? apiMsg : (atomMsg.length > 0 ? atomMsg : '获取最新版本信息失败'))
      }
    }
  }

  private static async fetchText(url: string, useProxy: boolean, mixedPort: number,
    headers: Record<string, string>): Promise<string> {
    const request = http.createHttp()
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: 10000,
        readTimeout: 15000,
        usingCache: false,
        expectDataType: http.HttpDataType.STRING
      }
      if (useProxy) {
        options.usingProxy = AppReleaseUpdateService.httpProxy(mixedPort)
      }
      const response = await request.request(url, options)
      if (response.responseCode === 403 || response.responseCode === 429) {
        throw new Error(`GitHub 接口限流（HTTP ${response.responseCode}）`)
      }
      if (response.responseCode !== 200) {
        throw new Error(`HTTP ${response.responseCode}`)
      }
      return typeof response.result === 'string' ? response.result : JSON.stringify(response.result)
    } finally {
      request.destroy()
    }
  }

  private static async fetchLatestFromApi(useProxy: boolean, mixedPort: number): Promise<GithubRelease> {
    const content = await AppReleaseUpdateService.fetchText(APP_RELEASE_API, useProxy, mixedPort, {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'ClashBox-Enhanced-Update-Checker'
    })
    return JSON.parse(content) as GithubRelease
  }

  private static async fetchLatestFromAtom(useProxy: boolean, mixedPort: number): Promise<GithubRelease> {
    const atomXml = await AppReleaseUpdateService.fetchText(APP_RELEASES_ATOM_URL, useProxy, mixedPort, {
      'Accept': 'application/atom+xml, application/xml, text/xml',
      'User-Agent': 'ClashBox-Enhanced-Update-Checker'
    })
    const parsed = parseGithubReleasesAtom(atomXml)
    if (!parsed) {
      throw new Error('未能解析 Release Atom 订阅内容')
    }
    let assets: RawGithubAsset[] = []
    try {
      const expandedUrl = `${APP_RELEASES_URL}/expanded_assets/${encodeURIComponent(parsed.tagName)}`
      const assetsHtml = await AppReleaseUpdateService.fetchText(expandedUrl, useProxy, mixedPort, {
        'Accept': 'text/html',
        'X-Requested-With': 'XMLHttpRequest',
        'User-Agent': 'ClashBox-Enhanced-Update-Checker'
      })
      assets = parseExpandedAssetsHtml(assetsHtml)
    } catch (err) {
      hilog.warn(0xC042, 'AppUpdate',
        `拉取 expanded_assets 失败，回退按 Release 正文推导附件：${(err as Error)?.message || 'unknown'}`)
    }
    if (assets.length === 0) {
      const fallbackNameMatch = parsed.body.match(/(ClashBox-Enhanced-[^\s`]+\.hap(?:\.gz)?)/i)
      if (fallbackNameMatch && fallbackNameMatch[1]) {
        const assetName = fallbackNameMatch[1].trim()
        assets = [{
          name: assetName,
          size: 0,
          browser_download_url: `${APP_RELEASES_URL}/download/${parsed.tagName}/${assetName}`
        }]
      }
    }
    return {
      tag_name: parsed.tagName,
      name: parsed.name,
      published_at: parsed.publishedAt,
      html_url: parsed.htmlUrl,
      body: parsed.body,
      draft: false,
      prerelease: false,
      assets
    }
  }

  private static httpProxy(mixedPort: number): connection.HttpProxy {
    return { host: '127.0.0.1', port: mixedPort > 0 ? mixedPort : 7890, exclusionList: [] }
  }

  private static safeReleaseUrl(value: string): string {
    const normalized = value.trim()
    return new RegExp(`^${APP_REPOSITORY_URL}/releases/`, 'i').test(normalized) ?
      normalized : APP_RELEASES_URL
  }
}
