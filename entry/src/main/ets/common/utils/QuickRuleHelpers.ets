export type QuickRuleAction = 'DIRECT' | 'MATCH' | 'REJECT'

export interface QuickRuleTarget {
  ruleType: 'DOMAIN-SUFFIX' | 'IP-CIDR' | 'IP-CIDR6'
  value: string
  display: string
}

export interface QuickRuleUpsertResult {
  rules: string[]
  rule: string
  replaced: boolean
}

export interface ParsedRuleEntry {
  index: number
  type: string
  payload: string
  target: string
  extra: string
  raw: string
  category: 'direct' | 'proxy' | 'reject'
}

const IPV4_REGEX = /^(\d{1,3}\.){3}\d{1,3}$/
const IPV6_REGEX = /^[0-9a-fA-F:]+$/

function isValidIpv4(host: string): boolean {
  if (!IPV4_REGEX.test(host)) return false
  const parts = host.split('.')
  for (let i = 0; i < parts.length; i++) {
    const n = Number(parts[i])
    if (!Number.isInteger(n) || n < 0 || n > 255) return false
  }
  return true
}

function isValidIpv6(host: string): boolean {
  return host.includes(':') && IPV6_REGEX.test(host)
}

function cleanHostCandidate(raw: string): string {
  let value = `${raw ?? ''}`.trim()
  if (value.length === 0) return ''
  // Strip scheme if accidentally passed
  const schemeIdx = value.indexOf('://')
  if (schemeIdx >= 0) {
    value = value.slice(schemeIdx + 3)
  }
  // Strip path/query/hash
  const slashIdx = value.indexOf('/')
  if (slashIdx >= 0) {
    value = value.slice(0, slashIdx)
  }
  // Bracketed IPv6 with optional port: [2001:db8::1]:443
  if (value.startsWith('[')) {
    const endBracket = value.indexOf(']')
    if (endBracket > 1) {
      value = value.slice(1, endBracket)
    }
  } else {
    // Strip trailing :port for IPv4 or domain (leave pure IPv6 intact)
    const firstColon = value.indexOf(':')
    const lastColon = value.lastIndexOf(':')
    if (firstColon > 0 && firstColon === lastColon) {
      value = value.slice(0, firstColon)
    }
  }
  return value.trim().replace(/\.+$/, '').toLowerCase()
}

/**
 * 从连接/请求记录的 host / destinationIP 中提取适合一键分流的规则目标。
 * 优先使用域名（DOMAIN-SUFFIX），无域名时退回目标 IP（IP-CIDR / IP-CIDR6）。
 */
export function extractQuickRuleTarget(rawHost: string, rawDestinationIp: string = ''): QuickRuleTarget | null {
  const host = cleanHostCandidate(rawHost)
  const ip = cleanHostCandidate(rawDestinationIp)
  const candidate = host || ip
  if (!candidate) return null

  if (isValidIpv4(candidate)) {
    return {
      ruleType: 'IP-CIDR',
      value: `${candidate}/32`,
      display: candidate
    }
  }
  if (isValidIpv6(candidate)) {
    return {
      ruleType: 'IP-CIDR6',
      value: `${candidate}/128`,
      display: candidate
    }
  }
  // Reject whitespace or malformed commas that would break Clash rule syntax
  if (/[\s,]/.test(candidate)) return null
  return {
    ruleType: 'DOMAIN-SUFFIX',
    value: candidate,
    display: candidate
  }
}

export function buildQuickRuleLine(target: QuickRuleTarget, action: QuickRuleAction): string {
  if (target.ruleType === 'IP-CIDR' || target.ruleType === 'IP-CIDR6') {
    return `${target.ruleType},${target.value},${action},no-resolve`
  }
  return `${target.ruleType},${target.value},${action}`
}

export function quickRuleActionLabel(action: QuickRuleAction): string {
  if (action === 'DIRECT') return '直连'
  if (action === 'REJECT') return '拦截'
  return '代理'
}

function ruleIdentityKey(rule: string): string {
  const parts = rule.split(',').map((p: string) => p.trim())
  if (parts.length < 2) return ''
  return `${parts[0].toUpperCase()}|${parts[1].toLowerCase()}`
}

/**
 * 在已有规则列表中插入或更新同目标的快捷规则，避免同一域名出现直连/代理冲突重复。
 */
export function upsertQuickRuleInList(existingRules: string[], newRule: string): QuickRuleUpsertResult {
  const trimmed = newRule.trim()
  const key = ruleIdentityKey(trimmed)
  const next: string[] = []
  let replaced = false
  for (let i = 0; i < existingRules.length; i++) {
    const current = existingRules[i].trim()
    if (!current) continue
    if (key.length > 0 && ruleIdentityKey(current) === key) {
      if (!replaced) {
        next.push(trimmed)
        replaced = true
      }
      continue
    }
    next.push(current)
  }
  if (!replaced) {
    next.unshift(trimmed)
  }
  return { rules: next, rule: trimmed, replaced }
}

function classifyRuleCategory(target: string): 'direct' | 'proxy' | 'reject' {
  const upper = target.trim().toUpperCase()
  if (upper === 'DIRECT') return 'direct'
  if (upper === 'REJECT' || upper === 'REJECT-DROP' || upper === 'PASS') return 'reject'
  return 'proxy'
}

export function parseRuleLine(rawLine: string, index: number): ParsedRuleEntry | null {
  let text = rawLine.trim()
  if (!text || text.startsWith('#')) return null
  if ((text.startsWith('"') && text.endsWith('"')) || (text.startsWith('\'') && text.endsWith('\''))) {
    text = text.slice(1, -1).trim()
  }
  const parts = text.split(',').map((p: string) => p.trim())
  if (parts.length < 2) return null
  const type = parts[0].toUpperCase()
  if (type === 'MATCH') {
    const target = parts[1] || ''
    return {
      index,
      type,
      payload: '兜底规则',
      target,
      extra: parts.slice(2).join(','),
      raw: text,
      category: classifyRuleCategory(target)
    }
  }
  if (parts.length < 3) return null
  const payload = parts[1]
  const target = parts[2]
  const extra = parts.slice(3).join(',')
  return {
    index,
    type,
    payload,
    target,
    extra,
    raw: text,
    category: classifyRuleCategory(target)
  }
}

/**
 * 轻量逐行提取 Clash/Mihomo YAML 中的 `rules:` 段落，避免对数千条规则做整文件重型解析。
 */
export function parseRuntimeRulesFromYaml(yamlText: string): ParsedRuleEntry[] {
  if (!yamlText) return []
  const lines = yamlText.split(/\r?\n/)
  let inRules = false
  let rulesIndent = -1
  const entries: ParsedRuleEntry[] = []
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]
    const trimmed = line.trim()
    if (!trimmed || trimmed.startsWith('#')) continue
    const indent = line.length - line.trimStart().length
    if (!inRules) {
      if (indent === 0 && /^rules\s*:\s*(#.*)?$/.test(trimmed)) {
        inRules = true
        rulesIndent = indent
      }
      continue
    }
    // Exited top-level rules block
    if (indent <= rulesIndent && !trimmed.startsWith('-')) {
      break
    }
    if (trimmed.startsWith('-')) {
      const value = trimmed.slice(1).trim()
      const parsed = parseRuleLine(value, entries.length + 1)
      if (parsed) entries.push(parsed)
    }
  }
  return entries
}

/**
 * 判断输入查询（例如用户输入的完整域名 `chat.openai.com` 或关键词）是否命中某条规则。
 */
export function doesRuleMatchQuery(entry: ParsedRuleEntry, rawQuery: string): boolean {
  const query = rawQuery.trim().toLowerCase()
  if (!query) return true
  const rawLower = entry.raw.toLowerCase()
  if (rawLower.includes(query)) return true

  // Domain-aware matching: typing `api.openai.com` highlights `DOMAIN-SUFFIX,openai.com,...`
  const payload = entry.payload.toLowerCase()
  if (entry.type === 'DOMAIN' && payload === query) return true
  if (entry.type === 'DOMAIN-SUFFIX' && (query === payload || query.endsWith(`.${payload}`))) return true
  if (entry.type === 'DOMAIN-KEYWORD' && payload.length > 0 && query.includes(payload)) return true
  return false
}

export function filterParsedRules(
  rules: ParsedRuleEntry[],
  keyword: string,
  category: 'all' | 'direct' | 'proxy' | 'reject' = 'all'
): ParsedRuleEntry[] {
  const q = keyword.trim().toLowerCase()
  const result: ParsedRuleEntry[] = []
  for (let i = 0; i < rules.length; i++) {
    const item = rules[i]
    if (category !== 'all' && item.category !== category) continue
    if (q.length > 0 && !doesRuleMatchQuery(item, q)) continue
    result.push(item)
  }
  return result
}
