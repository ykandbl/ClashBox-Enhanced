export interface HomeCardSpanMeta {
  key: string
  spanMultiple: number
  aspectRatio: number
}

export interface HomeCardEffectiveLayout {
  spanMultiple: number
  aspectRatio: number
}

export const LEGACY_DEFAULT_HOME_CARDS: string[] = [
  'speed',
  'mode',
  'data',
  'node',
  'ip',
  'f_node',
  'f_config'
]

export const BALANCED_DEFAULT_HOME_CARDS: string[] = [
  'speed',
  'mode',
  'data',
  'node',
  'config',
  'ip',
  'f_node',
  'f_config'
]

/**
 * Migrate untouched legacy default Home layouts (which left an orphan square
 * card next to an empty bottom-right gap) to the balanced 2x2 layout, while
 * preserving any user-customized layout verbatim.
 */
export function migrateLegacyHomeCardOrder(keys: string[]): string[] {
  if (keys.length !== LEGACY_DEFAULT_HOME_CARDS.length) {
    return keys
  }
  for (let i = 0; i < LEGACY_DEFAULT_HOME_CARDS.length; i++) {
    if (keys[i] !== LEGACY_DEFAULT_HOME_CARDS[i]) {
      return keys
    }
  }
  return BALANCED_DEFAULT_HOME_CARDS.slice()
}

/**
 * On 2-column phone layouts, if a single-column square card sits alone on a row
 * (immediately followed by a 2-column wide card or the end of the list), stretch
 * it to full width (aspectRatio 2.07) so the grid never shows an awkward empty
 * half-row gap.
 */
export function resolveTwoColumnHomeCardLayout(
  cards: HomeCardSpanMeta[],
  targetIndex: number,
  isTwoColumnGrid: boolean
): HomeCardEffectiveLayout {
  const current = cards[targetIndex]
  if (!current) {
    return { spanMultiple: 1, aspectRatio: 1 }
  }
  if (!isTwoColumnGrid || current.spanMultiple >= 2) {
    return { spanMultiple: current.spanMultiple, aspectRatio: current.aspectRatio }
  }
  let col = 0
  for (let i = 0; i < cards.length; i++) {
    const item = cards[i]
    if (item.spanMultiple >= 2) {
      col = 0
      continue
    }
    const next = i + 1 < cards.length ? cards[i + 1] : undefined
    const isOrphan = col === 0 && (!next || next.spanMultiple >= 2)
    if (i === targetIndex) {
      if (isOrphan) {
        return { spanMultiple: 2, aspectRatio: 2.07 }
      }
      return { spanMultiple: item.spanMultiple, aspectRatio: item.aspectRatio }
    }
    if (isOrphan) {
      col = 0
    } else {
      col = (col + 1) % 2
    }
  }
  return { spanMultiple: current.spanMultiple, aspectRatio: current.aspectRatio }
}

/**
 * Decide whether an IPPure refresh request should actually run.
 * Non-forced visibility events must never wipe an already-resolved IP card.
 */
export function shouldRunIpPureRefresh(
  force: boolean,
  hasResolvedIp: boolean
): boolean {
  if (force) return true
  return !hasResolvedIp
}
