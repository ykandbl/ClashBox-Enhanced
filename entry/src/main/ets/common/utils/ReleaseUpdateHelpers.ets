export interface RawGithubAsset {
  name?: string
  size?: number
  digest?: string
  download_count?: number
  browser_download_url?: string
}

export interface RawGithubReleaseSummary {
  tag_name?: string
  draft?: boolean
  assets?: RawGithubAsset[]
}

export interface ReleaseDownloadStats {
  totalDownloads: number
  latestReleaseDownloads: number
  displayText: string
  isApproximate: boolean
}

export interface SelectedReleaseAsset {
  name: string
  size: number
  downloadUrl: string
  sha256: string
}

const SAFE_DOWNLOAD_PREFIX: RegExp =
  /^https:\/\/github\.com\/ykandbl\/ClashBox-Enhanced\/releases\/download\//i

function versionParts(version: string): number[] {
  const match = version.trim().replace(/^v/i, '').match(/\d+/g)
  return (match ?? ['0', '0', '0']).slice(0, 3).map((part: string): number => Number(part))
}

export function isNewerAppVersion(latest: string, current: string): boolean {
  const latestParts = versionParts(latest)
  const currentParts = versionParts(current)
  for (let index = 0; index < 3; index++) {
    const latestPart = latestParts[index] ?? 0
    const currentPart = currentParts[index] ?? 0
    if (latestPart > currentPart) return true
    if (latestPart < currentPart) return false
  }
  return false
}

export function normalizedVersion(version: string): string {
  const value = version.trim()
  if (!value) return ''
  return value.startsWith('v') || value.startsWith('V') ? `v${value.slice(1)}` : `v${value}`
}

export function sanitizeDownloadUrl(value: string): string {
  const normalized = value.trim()
  return SAFE_DOWNLOAD_PREFIX.test(normalized) ? normalized : ''
}

/**
 * Extract 64-char hex SHA-256 from GitHub's native asset digest ("sha256:...")
 * or from the release notes checksum block ("<hex>  <filename>").
 */
export function extractSha256ForAsset(
  assetDigest: string,
  releaseBody: string,
  assetName: string
): string {
  const digestMatch = assetDigest.trim().match(/^sha256:([a-f0-9]{64})$/i)
  if (digestMatch && digestMatch[1]) {
    return digestMatch[1].toLowerCase()
  }
  if (!releaseBody || !assetName) return ''
  const escapedName = assetName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
  const linePattern = new RegExp(`([a-f0-9]{64})\\s+\\*?${escapedName}`, 'i')
  const bodyMatch = releaseBody.match(linePattern)
  return bodyMatch && bodyMatch[1] ? bodyMatch[1].toLowerCase() : ''
}

/**
 * Prefer the uncompressed unsigned .hap so users can sign directly without
 * unzipping; fall back to .hap.gz when only the compressed package exists.
 */
export function selectPreferredReleaseAsset(
  assets: RawGithubAsset[],
  releaseBody: string
): SelectedReleaseAsset {
  const validAssets = assets.filter((item: RawGithubAsset): boolean =>
    sanitizeDownloadUrl(`${item.browser_download_url ?? ''}`).length > 0)
  let chosen = validAssets.find((item: RawGithubAsset): boolean =>
    `${item.name ?? ''}`.toLowerCase().endsWith('.hap'))
  if (!chosen) {
    chosen = validAssets.find((item: RawGithubAsset): boolean =>
      `${item.name ?? ''}`.toLowerCase().endsWith('.hap.gz'))
  }
  if (!chosen) {
    return { name: '', size: 0, downloadUrl: '', sha256: '' }
  }
  const name = `${chosen.name ?? ''}`.trim()
  return {
    name,
    size: Number(chosen.size ?? 0),
    downloadUrl: sanitizeDownloadUrl(`${chosen.browser_download_url ?? ''}`),
    sha256: extractSha256ForAsset(`${chosen.digest ?? ''}`, releaseBody, name)
  }
}

/**
 * Turn GitHub Release Markdown into clean, readable plain text for ArkUI:
 * removes the trailing download/SHA-256 boilerplate (shown natively in UI)
 * and cleans Markdown punctuation while preserving all changelog content.
 */
export function formatReleaseBodyForDisplay(rawBody: string): string {
  if (!rawBody) return ''
  let text = rawBody.replace(/\r\n/g, '\n').trim()
  // Trim trailing boilerplate section starting at horizontal rule + 安装包说明 / SHA-256
  const footerIdx = text.search(/\n---+\s*\n+#{1,3}\s*(安装包说明|SHA-256)/i)
  if (footerIdx > 0) {
    text = text.slice(0, footerIdx).trim()
  } else {
    const shaIdx = text.search(/\n#{1,3}\s*SHA-256\b/i)
    if (shaIdx > 0) {
      text = text.slice(0, shaIdx).trim()
    }
  }
  const lines = text.split('\n')
  const formatted: string[] = []
  for (const rawLine of lines) {
    const trimmed = rawLine.trim()
    if (!trimmed) {
      if (formatted.length > 0 && formatted[formatted.length - 1] !== '') {
        formatted.push('')
      }
      continue
    }
    if (/^#{1,2}\s+/.test(trimmed)) {
      const title = trimmed.replace(/^#{1,2}\s+/, '').trim()
      if (title.length > 0) {
        formatted.push(title)
      }
      continue
    }
    if (/^#{3,6}\s+/.test(trimmed)) {
      const section = trimmed.replace(/^#{3,6}\s+/, '').trim()
      if (section.length > 0) {
        formatted.push(`【${section}】`)
      }
      continue
    }
    const cleaned = trimmed
      .replace(/^[-*]\s+/, '• ')
      .replace(/\*\*([^*]+)\*\*/g, '$1')
      .replace(/`([^`]+)`/g, '$1')
    formatted.push(cleaned)
  }
  const result = formatted.join('\n').trim()
  return result.length > 3200 ? `${result.slice(0, 3200)}…` : result
}

export function formatByteSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B'
  if (bytes < 1024) return `${Math.round(bytes)} B`
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
}

export function formatDownloadSpeed(bytesPerSec: number): string {
  if (!Number.isFinite(bytesPerSec) || bytesPerSec <= 0) return '0 KB/s'
  if (bytesPerSec < 1024 * 1024) return `${(bytesPerSec / 1024).toFixed(0)} KB/s`
  return `${(bytesPerSec / (1024 * 1024)).toFixed(1)} MB/s`
}

export function formatDownloadCount(count: number): string {
  if (!Number.isFinite(count) || count < 0) return '0'
  const rounded = Math.round(count)
  return rounded.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',')
}

/**
 * Sum download_count across all published (non-draft) GitHub Releases.
 */
export function sumReleaseDownloads(
  releases: RawGithubReleaseSummary[],
  latestTag: string = ''
): ReleaseDownloadStats {
  let totalDownloads = 0
  let latestReleaseDownloads = 0
  const targetTag = normalizedVersion(latestTag).toLowerCase()
  let matchedLatest = false

  for (const rel of releases) {
    if (!rel || rel.draft === true) continue
    const assets = Array.isArray(rel.assets) ? rel.assets : []
    let releaseTotal = 0
    for (const asset of assets) {
      const count = Number(asset?.download_count ?? 0)
      if (Number.isFinite(count) && count > 0) {
        releaseTotal += count
      }
    }
    totalDownloads += releaseTotal
    const relTag = normalizedVersion(`${rel.tag_name ?? ''}`).toLowerCase()
    if (!matchedLatest && ((targetTag.length > 0 && relTag === targetTag) || targetTag.length === 0)) {
      latestReleaseDownloads = releaseTotal
      matchedLatest = true
    }
  }

  return {
    totalDownloads,
    latestReleaseDownloads,
    displayText: formatDownloadCount(totalDownloads),
    isApproximate: false
  }
}

/**
 * Parse shields.io JSON endpoint for GitHub total release downloads
 * (rate-limit-free fallback backed by real GitHub Release stats).
 */
export function parseShieldsDownloadCount(jsonText: string): string {
  if (!jsonText) return ''
  try {
    const parsed = JSON.parse(jsonText) as Record<string, Object>
    const raw = `${parsed['value'] ?? parsed['message'] ?? ''}`.trim()
    if (!raw) return ''
    if (/^\d+(?:\.\d+)?[kKmMbB]?$/.test(raw)) {
      return raw
    }
    return ''
  } catch (_) {
    return ''
  }
}

export interface ParsedAtomRelease {
  tagName: string
  name: string
  publishedAt: string
  htmlUrl: string
  body: string
}

function decodeHtmlEntities(input: string): string {
  return input
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
}

function htmlFragmentToMarkdown(html: string): string {
  const converted = html
    .replace(/<h1[^>]*>([\s\S]*?)<\/h1>/gi, '\n# $1\n')
    .replace(/<h2[^>]*>([\s\S]*?)<\/h2>/gi, '\n## $1\n')
    .replace(/<h3[^>]*>([\s\S]*?)<\/h3>/gi, '\n### $1\n')
    .replace(/<hr\s*\/?>/gi, '\n---\n')
    .replace(/<li[^>]*>([\s\S]*?)<\/li>/gi, '\n- $1\n')
    .replace(/<p[^>]*>([\s\S]*?)<\/p>/gi, '\n$1\n')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<pre[^>]*>([\s\S]*?)<\/pre>/gi, '\n$1\n')
    .replace(/<[^>]+>/g, '')
  return decodeHtmlEntities(converted)
    .replace(/\r\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim()
}

/**
 * Parse GitHub's public releases.atom feed (not subject to api.github.com's
 * 60 req/hr unauthenticated rate limit on shared proxy / CGNAT IPs).
 */
export function parseGithubReleasesAtom(atomXml: string): ParsedAtomRelease | null {
  if (!atomXml) return null
  const entryMatch = atomXml.match(/<entry>([\s\S]*?)<\/entry>/i)
  if (!entryMatch || !entryMatch[1]) return null
  const entry = entryMatch[1]

  const linkMatch = entry.match(/<link[^>]*href="(https:\/\/github\.com\/ykandbl\/ClashBox-Enhanced\/releases\/tag\/([^"]+))"/i)
  if (!linkMatch || !linkMatch[1] || !linkMatch[2]) return null
  const htmlUrl = linkMatch[1].trim()
  const tagName = decodeURIComponent(linkMatch[2].trim())

  const titleMatch = entry.match(/<title[^>]*>([\s\S]*?)<\/title>/i)
  const updatedMatch = entry.match(/<updated[^>]*>([\s\S]*?)<\/updated>/i)
  const contentMatch = entry.match(/<content[^>]*>([\s\S]*?)<\/content>/i)

  const name = titleMatch && titleMatch[1] ? decodeHtmlEntities(titleMatch[1].trim()) : tagName
  const publishedAt = updatedMatch && updatedMatch[1] ? updatedMatch[1].trim() : ''
  const rawHtml = contentMatch && contentMatch[1] ? decodeHtmlEntities(contentMatch[1]) : ''
  const body = htmlFragmentToMarkdown(rawHtml)

  return { tagName, name, publishedAt, htmlUrl, body }
}

function parseHumanSizeBytes(label: string): number {
  const match = label.match(/([\d.]+)\s*(B|KB|MB|GB)\b/i)
  if (!match || !match[1] || !match[2]) return 0
  const val = Number(match[1])
  if (!Number.isFinite(val) || val <= 0) return 0
  const unit = match[2].toUpperCase()
  if (unit === 'GB') return Math.round(val * 1024 * 1024 * 1024)
  if (unit === 'MB') return Math.round(val * 1024 * 1024)
  if (unit === 'KB') return Math.round(val * 1024)
  return Math.round(val)
}

interface AssetHrefMatch {
  relPath: string
  index: number
}

/**
 * Parse GitHub's /releases/expanded_assets/<tag> HTML fragment to obtain
 * asset filenames, download URLs, approximate sizes, and sha256 digests.
 */
export function parseExpandedAssetsHtml(html: string): RawGithubAsset[] {
  if (!html) return []
  const assets: RawGithubAsset[] = []
  const hrefRegex = /href="(\/ykandbl\/ClashBox-Enhanced\/releases\/download\/[^"]+)"/gi
  const matches: AssetHrefMatch[] = []
  let match: RegExpExecArray | null = hrefRegex.exec(html)
  while (match !== null) {
    matches.push({ relPath: match[1], index: match.index })
    match = hrefRegex.exec(html)
  }
  for (let i = 0; i < matches.length; i++) {
    const start = matches[i].index
    const end = i + 1 < matches.length ? matches[i + 1].index : Math.min(html.length, start + 2000)
    const slice = html.slice(start, end)
    const relPath = matches[i].relPath
    const parts = relPath.split('/')
    const rawName = parts.length > 0 ? parts[parts.length - 1] : ''
    let name = rawName
    try {
      name = decodeURIComponent(rawName)
    } catch (_) {}
    const digestMatch = slice.match(/sha256:([a-f0-9]{64})/i)
    const sizeMatch = slice.match(/>(\s*[\d.]+\s*(?:B|KB|MB|GB)\s*)</i)
    assets.push({
      name,
      size: sizeMatch && sizeMatch[1] ? parseHumanSizeBytes(sizeMatch[1]) : 0,
      digest: digestMatch && digestMatch[1] ? `sha256:${digestMatch[1].toLowerCase()}` : '',
      browser_download_url: `https://github.com${relPath}`
    })
  }
  return assets
}
