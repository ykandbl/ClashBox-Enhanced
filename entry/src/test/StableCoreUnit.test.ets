import { describe, it, expect } from '@ohos/hypium'
import { Profile, ProfileType, SubscriptionInfo } from 'proxy_core'
import { formatQuotaBytes } from '../main/ets/common/utils/QuotaFormatUtil'
import SubscriptionCompatibilityService from '../main/ets/common/utils/SubscriptionCompatibilityService'
import NodeQualityService, { medianNumber, nodeQualityCacheKey, selectQualityCandidates,
  autoFailoverHistoryScore, dailyExperienceScore, summarizeNodeQualityHistory,
  transferSpeedMbps } from '../main/ets/common/utils/NodeQualityService'

export default function stableCoreUnitTest() {
  describe('stableCoreUnitTest', () => {
    it('keepsFractionalQuotaInsteadOfRoundingToIntegerGb', 0, () => {
      expect(formatQuotaBytes(1.51 * Math.pow(1024, 3))).assertEqual('1.51 GB')
      expect(formatQuotaBytes(80 * Math.pow(1024, 3))).assertEqual('80 GB')
      expect(formatQuotaBytes(989 * Math.pow(1024, 2))).assertEqual('989 MB')
    })

    it('parsesStandardSubscriptionUserInfoHeader', 0, () => {
      const info = SubscriptionInfo.formHString(
        'upload=536870912; download=1084479242; total=85899345920; expire=1790092800')
      expect(info.upload + info.download).assertEqual(1621350154)
      expect(info.total).assertEqual(85899345920)
      expect(formatQuotaBytes(info.upload + info.download)).assertEqual('1.51 GB')
      expect(info.state).assertEqual('known')
    })

    it('doesNotInventUnlimitedQuotaWhenTotalIsMissing', 0, () => {
      const info = SubscriptionInfo.formHString('upload=1024; download=2048')
      expect(info.total).assertEqual(0)
      expect(info.state).assertEqual('header-no-total')
    })

    it('keepsCoreLoadFailureIndependentFromSubscriptionRepair', 0, () => {
      const profile = new Profile(ProfileType.Url, 'https://example.com/sub')
      profile.subscriptionState = 'ok'
      profile.subscriptionError = ''
      profile.subscriptionPendingRepair = false
      profile.subscriptionRetryAt = 0
      profile.markCoreLoadFailure('fixture core apply failure', 1234)
      expect(profile.coreLoadState).assertEqual('error')
      expect(profile.coreLoadedAt).assertEqual(1234)
      expect(profile.subscriptionState).assertEqual('ok')
      expect(profile.subscriptionError).assertEqual('')
      expect(profile.subscriptionPendingRepair).assertFalse()
      expect(profile.subscriptionRetryAt).assertEqual(0)
    })

    it('recognizesClashYamlAndJsonSubscriptions', 0, () => {
      const yaml = SubscriptionCompatibilityService.inspectClashContent(
        'proxies:\n  - name: fixture-a\n    type: ss\n    server: example.com\n    port: 443\n')
      expect(yaml.valid).assertTrue()
      expect(yaml.format).assertEqual('Clash YAML')
      expect(yaml.proxyCount).assertEqual(1)

      const json = SubscriptionCompatibilityService.inspectClashContent(
        '{"proxies":[{"name":"fixture-b","type":"ss","server":"example.com","port":443}]}')
      expect(json.valid).assertTrue()
      expect(json.format).assertEqual('Clash JSON')
      expect(json.proxyCount).assertEqual(1)
    })

    it('recognizesProviderOnlySubscriptionAndRejectsErrorPages', 0, () => {
      const provider = SubscriptionCompatibilityService.inspectClashContent(
        'proxy-providers:\n  service-a:\n    type: http\n    url: https://example.com/sub\n')
      expect(provider.valid).assertTrue()
      expect(provider.providerCount).assertEqual(1)
      const providers = SubscriptionCompatibilityService.inspectClashContent(
        'proxy-providers:\n  service-a:\n    type: http\n  service-b:\n    type: file\n')
      expect(providers.providerCount).assertEqual(2)
      const jsonProviders = SubscriptionCompatibilityService.inspectClashContent(
        '{"proxy-providers":{"service-a":{"type":"http"},"service-b":{"type":"file"}}}')
      expect(jsonProviders.providerCount).assertEqual(2)
      expect(SubscriptionCompatibilityService.inspectClashContent('<html>captcha</html>').valid).assertFalse()
    })

    it('calculatesNodeTransferSpeedInDecimalMbps', 0, () => {
      expect(transferSpeedMbps(1024 * 1024, 1000)).assertEqual(8.39)
      expect(transferSpeedMbps(0, 1000)).assertEqual(0)
      expect(medianNumber([410, 110, 210])).assertEqual(210)
    })

    it('selectsOnlyTheFastestSuccessfulQualityCandidates', 0, () => {
      const selected = selectQualityCandidates([
        { name: 'slow', delay: 800, status: 'ok' },
        { name: 'failed', delay: -1, status: 'failed' },
        { name: 'fast', delay: 120, status: 'ok' },
        { name: 'middle', delay: 320, status: 'ok' },
        { name: 'fourth', delay: 900, status: 'ok' }
      ], 3)
      expect(selected.join(',')).assertEqual('fast,middle,slow')
      expect(NodeQualityService.expectedTrafficBytes('stability')).assertEqual(640 * 1024)
      expect(NodeQualityService.expectedTrafficBytes('bandwidth')).assertEqual(0)
      expect(NodeQualityService.expectedTrafficBytes('bandwidth_economy')).assertEqual(0)
      expect(NodeQualityService.expectedTrafficBytes('bandwidth_standard')).assertEqual(0)
      expect(NodeQualityService.expectedTrafficBytes('bandwidth_full')).assertEqual(0)
      expect(nodeQualityCacheKey('profile', 'group-a', 'same-node'))
        .assertEqual(nodeQualityCacheKey('profile', 'group-b', 'same-node'))
    })

    it('scoresStableDailyExperienceAboveUnstableRawBandwidth', 0, () => {
      const stable = NodeQualityService.fromCore('p', 1, 'g', 'stable',
        'bandwidth_single_sustained', 'ok', '样本稳定', 0, 0, 100,
        60, 15, 0, '', '', true, 8, 10)
      const unstable = NodeQualityService.fromCore('p', 1, 'g', 'unstable',
        'bandwidth_single_sustained', 'ok', '波动大', 0, 0, 85,
        300, 80, 0, '', '', false, 75, 80)
      expect(dailyExperienceScore(stable, 120) > dailyExperienceScore(unstable, 500)).assertTrue()
    })

    it('prefersRepeatedReliableHistoryForAutomaticFailover', 0, () => {
      const steady = summarizeNodeQualityHistory([
        { profileId: 'p', profileUpdatedAt: 1, group: 'g', name: 'steady',
          mode: 'bandwidth_single_sustained', status: 'ok', checkedAt: 1, latencyMs: 120,
          successRate: 100, downloadMbps: 40, uploadMbps: 12, reliable: true,
          downloadVariationPercent: 8, uploadVariationPercent: 10, experienceScore: 85 },
        { profileId: 'p', profileUpdatedAt: 1, group: 'g', name: 'steady',
          mode: 'bandwidth_single_sustained', status: 'ok', checkedAt: 2, latencyMs: 130,
          successRate: 100, downloadMbps: 42, uploadMbps: 13, reliable: true,
          downloadVariationPercent: 9, uploadVariationPercent: 11, experienceScore: 87 }
      ])
      const broken = summarizeNodeQualityHistory([
        { profileId: 'p', profileUpdatedAt: 1, group: 'g', name: 'broken', mode: 'stability',
          status: 'failed', checkedAt: 1, latencyMs: 0, successRate: 0, downloadMbps: 0,
          uploadMbps: 0, reliable: false, downloadVariationPercent: 100,
          uploadVariationPercent: 100, experienceScore: 0 }
      ])
      expect(autoFailoverHistoryScore(steady) > autoFailoverHistoryScore(broken)).assertTrue()
    })
  })
}
