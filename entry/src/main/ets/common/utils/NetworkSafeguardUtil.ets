export interface NetworkHealthIssue {
  code: string
  severity: 'warn' | 'error'
  title: string
  detail: string
}

export interface NetworkHealthReport {
  ok: boolean
  tunIpv4: string
  fakeIpRange: string
  dnsOverrideEnabled: boolean
  tunDnsLoopEntries: string[]
  issues: NetworkHealthIssue[]
}

export interface NetworkConfigInspectInput {
  tunIpv4?: string
  dnsEnable?: boolean
  overrideDns?: boolean
  enhancedMode?: string
  fakeIpRange?: string
  nameservers?: string[]
  defaultNameservers?: string[]
  fallbackNameservers?: string[]
}

export interface SearchableProxyItem {
  readonly name: string
  type: string
}

export interface PhysicalNetworkSnapshot {
  iface: string
  bearer: string
  ipv4Addresses: string[]
  dnsServers: string[]
  updatedAt: number
}

const DEFAULT_TUN_IPV4_CIDR = '172.19.0.1/30'
const DEFAULT_FAKE_IP_RANGE = '198.18.0.1/16'

/**
 * Parse an IPv4 dotted-quad string to an unsigned 32-bit integer, or null if invalid.
 */
export function parseIpv4ToUint32(ip: string): number | null {
  const parts = ip.trim().split('.')
  if (parts.length !== 4) return null
  let value = 0
  for (let i = 0; i < 4; i++) {
    if (!/^\d+$/.test(parts[i])) return null
    const octet = Number(parts[i])
    if (!Number.isInteger(octet) || octet < 0 || octet > 255) return null
    value = ((value << 8) | octet) >>> 0
  }
  return value
}

export interface Ipv4CidrRange {
  start: number
  end: number
  prefix: number
}

/**
 * Parse an IPv4 CIDR string (e.g. "172.19.0.1/30" or bare IPv4 "172.19.0.2").
 */
export function parseIpv4Cidr(cidr: string): Ipv4CidrRange | null {
  const raw = cidr.trim()
  if (!raw) return null
  const slashIdx = raw.indexOf('/')
  const ipPart = slashIdx >= 0 ? raw.slice(0, slashIdx) : raw
  const prefixPart = slashIdx >= 0 ? raw.slice(slashIdx + 1) : '32'
  const ipNum = parseIpv4ToUint32(ipPart)
  if (ipNum === null) return null
  if (!/^\d+$/.test(prefixPart)) return null
  const prefix = Number(prefixPart)
  if (!Number.isInteger(prefix) || prefix < 0 || prefix > 32) return null
  const mask = prefix === 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) >>> 0
  const start = (ipNum & mask) >>> 0
  const hostMask = (~mask) >>> 0
  const end = (start | hostMask) >>> 0
  return { start, end, prefix }
}

/**
 * Return true when two IPv4 CIDRs share at least one address.
 */
export function ipv4CidrsOverlap(cidrA: string, cidrB: string): boolean {
  const a = parseIpv4Cidr(cidrA)
  const b = parseIpv4Cidr(cidrB)
  if (!a || !b) return false
  return a.start <= b.end && b.start <= a.end
}

/**
 * Extract the host/IP token from a Clash DNS server URI (e.g. "udp://172.19.0.2:53",
 * "https://1.1.1.1/dns-query", "[fdfe:dcba:9876::2]:53", "172.19.0.2").
 */
export function extractDnsServerHost(entry: string): string {
  let raw = entry.trim()
  if (!raw) return ''
  // Strip trailing Mihomo interface/proxy suffix like "#DIRECT" or "&h3=true"
  const hashIdx = raw.indexOf('#')
  if (hashIdx >= 0) raw = raw.slice(0, hashIdx).trim()
  const schemeIdx = raw.indexOf('://')
  if (schemeIdx >= 0) {
    raw = raw.slice(schemeIdx + 3)
    const pathIdx = raw.indexOf('/')
    if (pathIdx >= 0) raw = raw.slice(0, pathIdx)
    const queryIdx = raw.indexOf('?')
    if (queryIdx >= 0) raw = raw.slice(0, queryIdx)
  }
  if (raw.startsWith('[')) {
    const endBracket = raw.indexOf(']')
    if (endBracket > 1) return raw.slice(1, endBracket).toLowerCase()
  }
  // If IPv4 with port ("172.19.0.2:53"), strip port; keep bare IPv6 intact.
  const firstColon = raw.indexOf(':')
  const lastColon = raw.lastIndexOf(':')
  if (firstColon > 0 && firstColon === lastColon) {
    return raw.slice(0, firstColon).toLowerCase()
  }
  return raw.toLowerCase()
}

/**
 * True if a DNS server address points back into the local TUN subnet or loopback,
 * which creates a DNS resolution self-loop when configured as an upstream server.
 */
export function isTunSelfLoopDns(entry: string, tunIpv4Cidr: string = DEFAULT_TUN_IPV4_CIDR): boolean {
  const host = extractDnsServerHost(entry)
  if (!host) return false
  if (host === '127.0.0.1' || host === '::1' || host === 'localhost' || host === '0.0.0.0') {
    return true
  }
  if (host.startsWith('127.')) return true
  if (host.startsWith('fdfe:dcba:9876:')) return true
  const tunRange = parseIpv4Cidr(tunIpv4Cidr)
  const hostIp = parseIpv4ToUint32(host)
  if (tunRange && hostIp !== null) {
    if (hostIp >= tunRange.start && hostIp <= tunRange.end) return true
  }
  return false
}

/**
 * Sanitize system physical DNS servers before injecting them into Mihomo:
 * trims, removes empty/self-loop entries, and preserves first-seen order without duplicates.
 */
export function filterPhysicalDnsServers(rawServers: string[],
  tunIpv4Cidr: string = DEFAULT_TUN_IPV4_CIDR): string[] {
  const seen = new Set<string>()
  const result: string[] = []
  for (const item of rawServers) {
    const trimmed = item.trim()
    if (!trimmed) continue
    if (isTunSelfLoopDns(trimmed, tunIpv4Cidr)) continue
    const key = trimmed.toLowerCase()
    if (seen.has(key)) continue
    seen.add(key)
    result.push(trimmed)
  }
  return result
}

/**
 * Inspect active Clash/TUN/DNS settings for common misconfigurations that break
 * traffic on HarmonyOS NEXT (TUN vs fake-ip-range overlap, TUN DNS self-loop,
 * fake-ip enabled while DNS module is off).
 */
export function inspectNetworkConfigHealth(input: NetworkConfigInspectInput): NetworkHealthReport {
  const tunIpv4 = (input.tunIpv4 ?? '').trim() || DEFAULT_TUN_IPV4_CIDR
  const fakeIpRange = (input.fakeIpRange ?? '').trim() || DEFAULT_FAKE_IP_RANGE
  const dnsOverrideEnabled = input.overrideDns === true
  const issues: NetworkHealthIssue[] = []

  if (ipv4CidrsOverlap(tunIpv4, fakeIpRange)) {
    issues.push({
      code: 'tun_fakeip_overlap',
      severity: 'error',
      title: 'TUN 网段与 Fake-IP 冲突',
      detail: `TUN 地址 ${tunIpv4} 与 fake-ip-range (${fakeIpRange}) 重叠，可能导致域名解析与路由异常。`
    })
  }

  const allDnsEntries: string[] = []
  if (input.nameservers) {
    for (const s of input.nameservers) allDnsEntries.push(s)
  }
  if (input.defaultNameservers) {
    for (const s of input.defaultNameservers) allDnsEntries.push(s)
  }
  if (input.fallbackNameservers) {
    for (const s of input.fallbackNameservers) allDnsEntries.push(s)
  }

  const tunDnsLoopEntries: string[] = []
  for (const entry of allDnsEntries) {
    if (isTunSelfLoopDns(entry, tunIpv4) && !tunDnsLoopEntries.includes(entry.trim())) {
      tunDnsLoopEntries.push(entry.trim())
    }
  }
  if (tunDnsLoopEntries.length > 0) {
    issues.push({
      code: 'tun_dns_self_loop',
      severity: 'error',
      title: 'DNS 上游存在回环地址',
      detail: `检测到本机/TUN DNS 地址 (${tunDnsLoopEntries.join(', ')}) 被填为上游 DNS，可能造成解析死循环。`
    })
  }

  if (dnsOverrideEnabled && input.dnsEnable === false && (input.enhancedMode ?? '') === 'fake-ip') {
    issues.push({
      code: 'fakeip_without_dns',
      severity: 'warn',
      title: 'Fake-IP 模式未启用内置 DNS',
      detail: '已开启 DNS 覆写且设为 fake-ip，但内置 DNS 开关处于关闭状态。'
    })
  }

  return {
    ok: issues.length === 0,
    tunIpv4,
    fakeIpRange,
    dnsOverrideEnabled,
    tunDnsLoopEntries,
    issues
  }
}

/**
 * Filter proxy items by whitespace-separated case-insensitive query tokens
 * matching either node name or protocol type.
 */
export function filterProxyItemsByQuery<T extends SearchableProxyItem>(items: T[], query: string): T[] {
  const normalized = query.trim().toLowerCase()
  if (!normalized) return items
  const tokens = normalized.split(/\s+/).filter((token: string): boolean => token.length > 0)
  if (tokens.length === 0) return items
  return items.filter((item: T): boolean => {
    const haystack = `${item.name ?? ''} ${item.type ?? ''}`.toLowerCase()
    for (const token of tokens) {
      if (haystack.indexOf(token) < 0) return false
    }
    return true
  })
}
