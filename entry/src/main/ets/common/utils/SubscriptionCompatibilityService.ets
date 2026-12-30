import { connection, http } from '@kit.NetworkKit'
import { SubscriptionInfo } from 'proxy_core/src/main/ets/models/Common'
import { parse, ParseOptions, SchemaOptions } from 'yaml'

interface RelaxedYamlOptions extends ParseOptions, SchemaOptions {}

const RELAXED_YAML_OPTIONS: RelaxedYamlOptions = {
  uniqueKeys: false,
  strict: false,
  merge: true
}

export interface SubscriptionDownloadOptions {
  preferredUserAgent?: string
  useProxy?: boolean
  mixedPort?: number
}

interface UserAgentCandidate {
  ua: string
  label: string
}

interface SubscriptionClashDocument {
  proxies?: Object[]
  'proxy-groups'?: Object[]
}

export interface SubscriptionStructure {
  valid: boolean
  format: string
  proxyCount: number
  providerCount: number
}

interface SubscriptionResponse {
  statusCode: number
  content: string
  headers: Object
}

export interface CompatibleSubscriptionDownload {
  content: string
  format: string
  proxyCount: number
  providerCount: number
  subscriptionInfo: SubscriptionInfo | null
  diagnostic: string
}

export interface ExtractedClipboardSubscription {
  url: string
  name: string
}

const COMPATIBLE_USER_AGENTS: UserAgentCandidate[] = [
  { ua: 'clash.meta/1.19.30', label: 'Mihomo' },
  { ua: 'Clash.Meta', label: 'Clash.Meta' },
  { ua: 'clash-verge/v2.4.2', label: 'Clash Verge' },
  { ua: 'Clash', label: 'Clash' },
  { ua: 'v2rayN/7.0', label: 'URI客户端' }
]

/**
 * 与服务商无关的订阅兼容入口。后端换模板时依次识别 Clash YAML/JSON、
 * 代理提供者配置、明文 URI 和 base64 URI；最终仍必须经过 Mihomo 核心校验
 * 才能原子替换旧文件。
 */
export class SubscriptionCompatibilityService {
  /** 规整用户输入/粘贴/扫码的订阅链接，支持自动解包 clash://install-config?url=... */
  static normalizeSubscriptionUrl(rawUrl: string): string {
    const trimmed = rawUrl.trim()
    if (!trimmed) return ''
    if (/^clash(?:meta|box)?:\/\/install-config/i.test(trimmed)) {
      const queryIndex = trimmed.indexOf('?')
      if (queryIndex >= 0) {
        const query = trimmed.slice(queryIndex + 1).split('#')[0]
        for (const pair of query.split('&')) {
          const eq = pair.indexOf('=')
          const key = (eq >= 0 ? pair.slice(0, eq) : pair).trim().toLowerCase()
          if (key === 'url' && eq >= 0) {
            const encoded = pair.slice(eq + 1).trim()
            try {
              return decodeURIComponent(encoded).trim()
            } catch (_) {
              return encoded
            }
          }
        }
      }
    }
    return trimmed
  }

  /**
   * 从剪贴板文本中提取订阅链接（支持 clash://install-config?...、裸 http(s) 链接，
   * 以及夹杂中文说明的机场复制文案），并尝试提取配置名称。
   */
  static extractSubscriptionFromClipboardText(rawText: string): ExtractedClipboardSubscription | null {
    const text = `${rawText ?? ''}`.trim()
    if (!text) return null

    // 1. 优先匹配 clash:// / clashmeta:// / clashbox:// 深链
    const clashSchemeMatch = text.match(/clash(?:meta|box)?:\/\/[^\s<>"'，。；！？）】》]+/i)
    if (clashSchemeMatch && clashSchemeMatch[0]) {
      const deepLink = clashSchemeMatch[0].replace(/[.,;:!?)\]】》"'，。]+$/, '')
      const extractedUrl = SubscriptionCompatibilityService.normalizeSubscriptionUrl(deepLink)
      if (/^https?:\/\/\S+/i.test(extractedUrl)) {
        let name = ''
        const qIndex = deepLink.indexOf('?')
        if (qIndex >= 0) {
          const query = deepLink.slice(qIndex + 1).split('#')[0]
          for (const pair of query.split('&')) {
            const eq = pair.indexOf('=')
            const key = (eq >= 0 ? pair.slice(0, eq) : pair).trim().toLowerCase()
            if (key === 'name' && eq >= 0) {
              try {
                name = decodeURIComponent(pair.slice(eq + 1)).trim()
              } catch (_) {
                name = pair.slice(eq + 1).trim()
              }
              break
            }
          }
        }
        return { url: extractedUrl, name }
      }
    }

    // 2. 匹配文本中的第一条 http(s) 订阅链接
    const httpMatch = text.match(/https?:\/\/[^\s<>"'，。；！？）】》]+/i)
    if (!httpMatch || !httpMatch[0]) return null
    const cleaned = httpMatch[0].replace(/[.,;:!?)\]】》"'，。]+$/, '')
    if (!/^https?:\/\/[^\s/$.?#].[^\s]*$/i.test(cleaned)) return null

    // 从 URL 片段 #名称 或主机名推导默认配置名
    let suggestedName = ''
    const hashIndex = cleaned.indexOf('#')
    if (hashIndex >= 0 && hashIndex + 1 < cleaned.length) {
      const rawHash = cleaned.slice(hashIndex + 1).trim()
      try {
        suggestedName = decodeURIComponent(rawHash).trim()
      } catch (_) {
        suggestedName = rawHash
      }
    }
    if (!suggestedName) {
      const hostMatch = cleaned.match(/^https?:\/\/([^/:?#]+)/i)
      if (hostMatch && hostMatch[1]) {
        suggestedName = hostMatch[1]
      }
    }
    return { url: cleaned, name: suggestedName }
  }

  /** 仅移除 flag 查询参数，保留 token 等其余参数与片段。 */
  static stripFlagQueryParam(rawUrl: string): string {
    const normalized = SubscriptionCompatibilityService.normalizeSubscriptionUrl(rawUrl)
    const queryStart = normalized.indexOf('?')
    if (queryStart < 0) return normalized
    const fragmentStart = normalized.indexOf('#', queryStart)
    const baseUrl = normalized.slice(0, queryStart)
    const queryString = fragmentStart < 0
      ? normalized.slice(queryStart + 1)
      : normalized.slice(queryStart + 1, fragmentStart)
    const fragment = fragmentStart < 0 ? '' : normalized.slice(fragmentStart)
    const keptPairs = queryString
      .split('&')
      .filter((pair: string): boolean => {
        if (!pair) return false
        const eq = pair.indexOf('=')
        const key = (eq >= 0 ? pair.slice(0, eq) : pair).trim().toLowerCase()
        return key !== 'flag'
      })
    if (keptPairs.length === 0) {
      return `${baseUrl}${fragment}`
    }
    return `${baseUrl}?${keptPairs.join('&')}${fragment}`
  }

  static async download(url: string, options?: SubscriptionDownloadOptions): Promise<CompatibleSubscriptionDownload> {
    const normalizedUrl = SubscriptionCompatibilityService.normalizeSubscriptionUrl(url)
    if (!/^https?:\/\//i.test(normalizedUrl)) throw new Error('订阅地址不是有效的 HTTP(S) URL')
    const candidates = SubscriptionCompatibilityService.buildUserAgentCandidates(options?.preferredUserAgent)
    const proxyModes: boolean[] = options?.useProxy === true ? [false, true] : [false]
    const mixedPort = options?.mixedPort && options.mixedPort > 0 ? options.mixedPort : 7890
    const failures: string[] = []
    let uriFallback = ''
    let metadata: SubscriptionInfo | null = null

    for (const viaProxy of proxyModes) {
      let consecutiveNetworkErrors = 0
      for (const candidate of candidates) {
        try {
          const response = await SubscriptionCompatibilityService.request(
            normalizedUrl, candidate.ua, viaProxy, mixedPort)
          consecutiveNetworkErrors = 0
          if (response.statusCode < 200 || response.statusCode >= 300) {
            failures.push(`${viaProxy ? '代理/' : ''}${candidate.label} HTTP ${response.statusCode}`)
            continue
          }
          metadata = SubscriptionCompatibilityService.readSubscriptionInfo(response.headers, response.content)
          SubscriptionCompatibilityService.rejectErrorDocument(response.content)
          const structure = SubscriptionCompatibilityService.inspectClashContent(response.content)
          if (structure.valid) {
            return {
              content: response.content,
              format: structure.format,
              proxyCount: structure.proxyCount,
              providerCount: structure.providerCount,
              subscriptionInfo: metadata,
              diagnostic: structure.providerCount > 0 ?
                `${structure.format} · ${structure.providerCount}个提供者` :
                `${structure.format} · ${structure.proxyCount}个节点`
            }
          }
          if (!uriFallback && SubscriptionCompatibilityService.isUriSubscription(response.content)) {
            uriFallback = response.content
          } else {
            failures.push(`${viaProxy ? '代理/' : ''}${candidate.label} 格式未识别`)
          }
        } catch (error) {
          const errMsg = (error as Error).message || `${error}`
          failures.push(`${viaProxy ? '代理/' : ''}${candidate.label} ${errMsg}`)
          const isDocError = errMsg.startsWith('返回') || errMsg.startsWith('服务端错误：')
          if (!isDocError) {
            consecutiveNetworkErrors++
            // 直连首轮即出现网络不可达/超时/重置且开启了 VPN 代理时，立刻切换本地代理重试，避免干等所有 UA 逐个超时。
            if (!viaProxy && proxyModes.length > 1 && consecutiveNetworkErrors >= 1) {
              break
            }
          }
        }
      }
      if (uriFallback) {
        return {
          content: uriFallback,
          format: 'URI/base64',
          proxyCount: 0,
          providerCount: 0,
          subscriptionInfo: metadata,
          diagnostic: 'URI/base64 · 等待核心转换'
        }
      }
    }
    throw new Error(`订阅兼容链全部失败：${SubscriptionCompatibilityService.compactFailures(failures)}`)
  }

  static inspectClashContent(content: string): SubscriptionStructure {
    try {
      // 许多机场模板含重复字段或 YAML 锚点合并（<<: *anchor）；yaml@2.8 默认 uniqueKeys: true 会整份拒收，
      // 放宽 uniqueKeys/strict 可与 Mihomo Go 核心宽容行为一致，同时仍拒绝真正损坏的语法。
      const config = parse(content, RELAXED_YAML_OPTIONS) as SubscriptionClashDocument
      if (!config || typeof config !== 'object') {
        return { valid: false, format: '', proxyCount: 0, providerCount: 0 }
      }
      const proxyCount = Array.isArray(config.proxies) ? config.proxies.length : 0
      // ArkTS 禁止按带连字符的字段名索引对象，因此从已经通过 YAML/JSON
      // 解析的原文统计顶层 provider 键；不能把 provider 内的 type/url 算进去。
      const providerCount = SubscriptionCompatibilityService.countProxyProviders(content)
      if (proxyCount === 0 && providerCount === 0) {
        return { valid: false, format: '', proxyCount: 0, providerCount: 0 }
      }
      const trimmed = content.trim()
      return {
        valid: true,
        format: trimmed.startsWith('{') ? 'Clash JSON' : 'Clash YAML',
        proxyCount: proxyCount,
        providerCount: providerCount
      }
    } catch (_) {
      return { valid: false, format: '', proxyCount: 0, providerCount: 0 }
    }
  }

  static sanitizeReason(reason: string): string {
    return reason.replace(/https?:\/\/[^\s]+/gi, '[url]')
      .replace(/[A-Za-z0-9_+\/=.-]{80,}/g, '[secret]')
      .substring(0, 300)
  }

  private static buildUserAgentCandidates(preferredUserAgent?: string): UserAgentCandidate[] {
    const result: UserAgentCandidate[] = []
    const seen = new Set<string>()
    const preferred = `${preferredUserAgent ?? ''}`.trim()
    if (preferred.length > 0) {
      seen.add(preferred.toLowerCase())
      result.push({ ua: preferred, label: '自定义UA' })
    }
    for (const item of COMPATIBLE_USER_AGENTS) {
      const key = item.ua.toLowerCase()
      if (!seen.has(key)) {
        seen.add(key)
        result.push(item)
      }
    }
    return result
  }

  private static httpProxy(mixedPort: number): connection.HttpProxy {
    return { host: '127.0.0.1', port: mixedPort > 0 ? mixedPort : 7890, exclusionList: [] }
  }

  private static async request(
    url: string,
    userAgent: string,
    useProxy: boolean = false,
    mixedPort: number = 7890
  ): Promise<SubscriptionResponse> {
    const request = http.createHttp()
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: {
          'User-Agent': userAgent,
          'Accept': 'text/yaml,text/plain,application/yaml,application/json,*/*',
          'Accept-Encoding': 'identity',
          'Cache-Control': 'no-cache'
        },
        connectTimeout: 15000,
        readTimeout: 15000,
        usingCache: false,
        maxLimit: 100 * 1024 * 1024,
        expectDataType: http.HttpDataType.STRING
      }
      if (useProxy) {
        options.usingProxy = SubscriptionCompatibilityService.httpProxy(mixedPort)
      }
      const response = await request.request(url, options)
      return {
        statusCode: response.responseCode,
        content: typeof response.result === 'string' ? response.result : '',
        headers: response.header
      }
    } finally {
      request.destroy()
    }
  }

  private static rejectErrorDocument(content: string): void {
    const trimmed = content.trim()
    if (!trimmed) throw new Error('返回正文为空')
    const lower = trimmed.substring(0, 4096).toLowerCase()
    if (lower.startsWith('<!doctype') || lower.startsWith('<html') ||
      /captcha|cloudflare challenge|document\.cookie|人机验证/.test(lower)) {
      throw new Error('返回登录页或人机验证页面')
    }
    if (trimmed.startsWith('{')) {
      try {
        const payload = JSON.parse(trimmed) as Record<string, Object>
        const message = payload['message'] ?? payload['msg'] ?? payload['error']
        if (message && !payload['proxies'] && !payload['proxy-providers']) {
          throw new Error(`服务端错误：${`${message}`.substring(0, 80)}`)
        }
      } catch (error) {
        if ((error as Error).message.startsWith('服务端错误：')) {
          throw new Error((error as Error).message)
        }
      }
    }
  }

  private static isUriSubscription(content: string): boolean {
    const trimmed = content.trim()
    if (/^\s*(?:ss|ssr|vmess|vless|trojan|hysteria2?|hy2|tuic|wireguard|wg|anytls|socks5?):\/\//im.test(trimmed)) {
      return true
    }
    const compact = trimmed.replace(/\s+/g, '')
    return compact.length >= 16 && compact.length <= 20 * 1024 * 1024 &&
      /^[A-Za-z0-9+\/=_-]+$/.test(compact)
  }

  private static countProxyProviders(content: string): number {
    const trimmed = content.trim()
    if (trimmed.startsWith('{')) {
      return SubscriptionCompatibilityService.countJsonProxyProviders(trimmed)
    }
    const lines = content.split(/\r?\n/)
    let baseIndent = -1
    let providerIndent = -1
    let count = 0
    for (const line of lines) {
      const providerHeader = line.match(/^(\s*)proxy-providers\s*:\s*(?:#.*)?$/)
      if (providerHeader) {
        baseIndent = providerHeader[1].length
        continue
      }
      if (baseIndent < 0 || line.trim().length === 0 || line.trim().startsWith('#')) continue
      const indent = line.length - line.trimStart().length
      if (indent <= baseIndent) break
      if (!/^\s+[^\s#][^:]*\s*:/.test(line)) continue
      if (providerIndent < 0) providerIndent = indent
      // 只统计 proxy-providers 的直接子键，不能把 type、url 等字段算成提供者。
      if (indent === providerIndent) count++
    }
    return count
  }

  /** 统计 JSON 中 proxy-providers 对象的直接成员，不受嵌套字段或数组影响。 */
  private static countJsonProxyProviders(content: string): number {
    const marker = content.search(/"proxy-providers"\s*:\s*\{/)
    if (marker < 0) return 0
    const openingBrace = content.indexOf('{', marker)
    if (openingBrace < 0) return 0
    let objectDepth = 0
    let arrayDepth = 0
    let count = 0
    let inString = false
    let escaped = false
    let expectingKey = false
    let readingTopLevelKey = false
    for (let index = openingBrace; index < content.length; index++) {
      const character = content.charAt(index)
      if (inString) {
        if (escaped) {
          escaped = false
        } else if (character === '\\') {
          escaped = true
        } else if (character === '"') {
          inString = false
          if (readingTopLevelKey) {
            count++
            readingTopLevelKey = false
          }
        }
        continue
      }
      if (character === '"') {
        inString = true
        readingTopLevelKey = objectDepth === 1 && arrayDepth === 0 && expectingKey
        if (readingTopLevelKey) expectingKey = false
      } else if (character === '{') {
        objectDepth++
        if (objectDepth === 1) expectingKey = true
      } else if (character === '}') {
        if (objectDepth === 1) break
        objectDepth--
      } else if (character === '[') {
        arrayDepth++
      } else if (character === ']') {
        arrayDepth--
      } else if (character === ',' && objectDepth === 1 && arrayDepth === 0) {
        expectingKey = true
      }
    }
    return count
  }

  private static readSubscriptionInfo(headers: Object, content: string): SubscriptionInfo | null {
    const raw = SubscriptionCompatibilityService.headerValue(headers, 'subscription-userinfo')
    if (raw) return SubscriptionInfo.formHString(raw)
    const fromConfig = SubscriptionInfo.formConfigText(content)
    return fromConfig.state === 'unknown' ? null : fromConfig
  }

  private static headerValue(headersObject: Object, name: string): string {
    const headers = headersObject as Record<string, string>
    const expected = name.toLowerCase()
    for (const key of Object.keys(headers)) {
      if (key.toLowerCase() === expected) return headers[key]
    }
    return ''
  }

  private static compactFailures(failures: string[]): string {
    const unique: string[] = []
    for (const failure of failures) {
      const safe = SubscriptionCompatibilityService.sanitizeReason(failure)
      if (!unique.includes(safe)) unique.push(safe)
    }
    return unique.slice(0, 4).join('；') || '没有返回可识别配置'
  }
}

export default SubscriptionCompatibilityService
