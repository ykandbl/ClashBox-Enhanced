#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('./resolve-typescript.cjs');

const root = path.resolve(__dirname, '..');

function loadTsModule(relPath) {
  const source = fs.readFileSync(path.join(root, relPath), 'utf8');
  const transpiled = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020
    },
    fileName: relPath
  }).outputText;
  const mod = { exports: {} };
  const fn = vm.runInThisContext(`(function(exports, require, module) {\n${transpiled}\n})`);
  fn(mod.exports, require, mod);
  return mod.exports;
}

const safeguard = loadTsModule('entry/src/main/ets/common/utils/NetworkSafeguardUtil.ets');
const diag = loadTsModule('entry/src/main/ets/common/utils/RuntimeDiagnosticsService.ets');
const homeLayout = loadTsModule('entry/src/main/ets/common/utils/HomeLayoutUtil.ets');
const releaseHelper = loadTsModule('entry/src/main/ets/common/utils/ReleaseUpdateHelpers.ets');
const quickRules = loadTsModule('entry/src/main/ets/common/utils/QuickRuleHelpers.ets');
const cardConst = loadTsModule('entry/src/main/ets/widget/model/FormCardConstant.ets');

let passed = 0;
function test(name, fn) {
  fn();
  passed += 1;
  console.log(`PASS: ${name}`);
}

test('ipv4CidrsOverlap detects overlapping and disjoint ranges', () => {
  assert.equal(safeguard.ipv4CidrsOverlap('172.19.0.1/30', '198.18.0.1/16'), false);
  assert.equal(safeguard.ipv4CidrsOverlap('172.19.0.1/30', '172.19.0.0/16'), true);
  assert.equal(safeguard.ipv4CidrsOverlap('172.19.0.1/30', '172.19.0.2/32'), true);
  assert.equal(safeguard.ipv4CidrsOverlap('172.19.0.1/30', '172.19.0.4/30'), false);
  assert.equal(safeguard.ipv4CidrsOverlap('10.0.0.1/24', '10.0.0.0/8'), true);
  assert.equal(safeguard.ipv4CidrsOverlap('invalid', '198.18.0.1/16'), false);
});

test('isTunSelfLoopDns catches TUN IPv4/IPv6 and loopback variants', () => {
  assert.equal(safeguard.isTunSelfLoopDns('172.19.0.2'), true);
  assert.equal(safeguard.isTunSelfLoopDns('udp://172.19.0.2:53'), true);
  assert.equal(safeguard.isTunSelfLoopDns('https://172.19.0.1/dns-query'), true);
  assert.equal(safeguard.isTunSelfLoopDns('127.0.0.1:5353'), true);
  assert.equal(safeguard.isTunSelfLoopDns('[::1]:53'), true);
  assert.equal(safeguard.isTunSelfLoopDns('fdfe:dcba:9876::2'), true);
  assert.equal(safeguard.isTunSelfLoopDns('[fdfe:dcba:9876::2]:53'), true);
  assert.equal(safeguard.isTunSelfLoopDns('223.5.5.5'), false);
  assert.equal(safeguard.isTunSelfLoopDns('https://dns.alidns.com/dns-query'), false);
  assert.equal(safeguard.isTunSelfLoopDns('1.1.1.1'), false);
});

test('filterPhysicalDnsServers strips self-loops and deduplicates', () => {
  const cleaned = safeguard.filterPhysicalDnsServers([
    ' 172.19.0.2 ',
    '223.5.5.5',
    '127.0.0.1',
    '119.29.29.29',
    '223.5.5.5',
    'fdfe:dcba:9876::2',
    ''
  ]);
  assert.deepEqual(cleaned, ['223.5.5.5', '119.29.29.29']);
});

test('inspectNetworkConfigHealth passes healthy defaults and flags overlap/loop', () => {
  const okReport = safeguard.inspectNetworkConfigHealth({
    tunIpv4: '172.19.0.1/30',
    dnsEnable: true,
    overrideDns: true,
    enhancedMode: 'fake-ip',
    fakeIpRange: '198.18.0.1/16',
    nameservers: ['https://223.5.5.5/dns-query', '119.29.29.29'],
    defaultNameservers: ['223.5.5.5']
  });
  assert.equal(okReport.ok, true);
  assert.equal(okReport.issues.length, 0);

  const badReport = safeguard.inspectNetworkConfigHealth({
    tunIpv4: '172.19.0.1/30',
    dnsEnable: false,
    overrideDns: true,
    enhancedMode: 'fake-ip',
    fakeIpRange: '172.19.0.0/16',
    nameservers: ['172.19.0.2', 'https://1.1.1.1/dns-query']
  });
  assert.equal(badReport.ok, false);
  const codes = badReport.issues.map(i => i.code);
  assert.ok(codes.includes('tun_fakeip_overlap'));
  assert.ok(codes.includes('tun_dns_self_loop'));
  assert.ok(codes.includes('fakeip_without_dns'));
});

test('filterProxyItemsByQuery supports multi-token case-insensitive matching', () => {
  const nodes = [
    { name: '🇯🇵 日本 01 IEPL', type: 'Trojan' },
    { name: '🇸🇬 新加坡 02', type: 'Vmess' },
    { name: '🇺🇸 美国 GPT 专线', type: 'Shadowsocks' },
    { name: '🇯🇵 日本 03 直连', type: 'Hysteria2' }
  ];
  assert.equal(safeguard.filterProxyItemsByQuery(nodes, '').length, 4);
  assert.equal(safeguard.filterProxyItemsByQuery(nodes, '   ').length, 4);
  assert.deepEqual(
    safeguard.filterProxyItemsByQuery(nodes, '日本 iepl').map(n => n.name),
    ['🇯🇵 日本 01 IEPL']
  );
  assert.deepEqual(
    safeguard.filterProxyItemsByQuery(nodes, 'vmess').map(n => n.name),
    ['🇸🇬 新加坡 02']
  );
  assert.deepEqual(
    safeguard.filterProxyItemsByQuery(nodes, '日本 hysteria2').map(n => n.name),
    ['🇯🇵 日本 03 直连']
  );
  assert.equal(safeguard.filterProxyItemsByQuery(nodes, '不存在的节点').length, 0);
});

test('buildRedactedDiagnostics redacts secrets and preserves network/probe summaries', () => {
  const output = diag.buildRedactedDiagnostics({
    generatedAt: '2026-12-26T08:00:00.000Z',
    appVersion: '2.2.0',
    coreVersion: 'v1.19.36-ohos.r45',
    vpnRunning: true,
    tunHealthy: true,
    backgroundTaskRunning: true,
    offlineRecordCount: 0,
    profiles: [{
      id: 'p1',
      subscriptionState: 'ok',
      subscriptionFormat: 'clash',
      subscriptionNodeCount: 50,
      lastGoodContentId: 'c1',
      subscriptionPendingRepair: false,
      subscriptionRetryAt: 0,
      coreLoadState: 'loaded',
      coreLoadedContentId: 'c1',
      coreLoadedAt: 123,
      lastError: 'failed https://example.com/sub?token=abc123'
    }],
    recentErrors: ['authorization: supersecret123']
  });
  assert.ok(!output.includes('example.com'));
  assert.ok(!output.includes('supersecret123'));
  assert.ok(output.includes('[redacted-url]'));
  assert.ok(output.includes('authorization=[redacted]'));
});

test('migrateLegacyHomeCardOrder upgrades untouched legacy default and preserves custom layouts', () => {
  const legacy = ['speed', 'mode', 'data', 'node', 'ip', 'f_node', 'f_config'];
  assert.deepEqual(
    homeLayout.migrateLegacyHomeCardOrder(legacy),
    ['speed', 'mode', 'data', 'node', 'config', 'ip', 'f_node', 'f_config']
  );
  const custom = ['speed', 'mode', 'data', 'ip'];
  assert.deepEqual(homeLayout.migrateLegacyHomeCardOrder(custom), custom);
});

test('resolveTwoColumnHomeCardLayout stretches orphan square card to full width on phone', () => {
  const cards = [
    { key: 'speed', spanMultiple: 2, aspectRatio: 2.07 },
    { key: 'mode', spanMultiple: 1, aspectRatio: 1 },
    { key: 'data', spanMultiple: 1, aspectRatio: 1 },
    { key: 'node', spanMultiple: 1, aspectRatio: 1 },
    { key: 'ip', spanMultiple: 2, aspectRatio: 2.07 }
  ];
  assert.deepEqual(homeLayout.resolveTwoColumnHomeCardLayout(cards, 1, true), { spanMultiple: 1, aspectRatio: 1 });
  assert.deepEqual(homeLayout.resolveTwoColumnHomeCardLayout(cards, 2, true), { spanMultiple: 1, aspectRatio: 1 });
  assert.deepEqual(homeLayout.resolveTwoColumnHomeCardLayout(cards, 3, true), { spanMultiple: 2, aspectRatio: 2.07 });
  assert.deepEqual(homeLayout.resolveTwoColumnHomeCardLayout(cards, 3, false), { spanMultiple: 1, aspectRatio: 1 });
});

test('shouldRunIpPureRefresh skips non-forced refresh when IP is already resolved', () => {
  assert.equal(homeLayout.shouldRunIpPureRefresh(false, true), false);
  assert.equal(homeLayout.shouldRunIpPureRefresh(false, false), true);
  assert.equal(homeLayout.shouldRunIpPureRefresh(true, true), true);
  assert.equal(homeLayout.shouldRunIpPureRefresh(true, false), true);
});

test('selectPreferredReleaseAsset prefers .hap and extracts SHA-256 from digest or body', () => {
  const sampleHex = 'bf2a9eed46d0369d2b3e1dd2e25e4d83788ce0dd550e467e7ef29e7e465e379f';
  const assets = [
    {
      name: 'ClashBox-Enhanced-v2.2.0-unsigned.hap.gz',
      size: 48930627,
      digest: 'sha256:3ddd68717810e87df71078b8bcffe71e21c8a5fefc80c0363f46deccb43523a0',
      browser_download_url: 'https://github.com/ykandbl/ClashBox-Enhanced/releases/download/v2.2.0/ClashBox-Enhanced-v2.2.0-unsigned.hap.gz'
    },
    {
      name: 'ClashBox-Enhanced-v2.2.0-unsigned.hap',
      size: 137447920,
      browser_download_url: 'https://github.com/ykandbl/ClashBox-Enhanced/releases/download/v2.2.0/ClashBox-Enhanced-v2.2.0-unsigned.hap'
    }
  ];
  const body = `## 2.2.0\n\n### 新特性\n- 修复 **主页** \`IPPure\` 问题\n\n---\n\n### 安装包说明\n未签名\n\n### SHA-256\n\`\`\`text\n${sampleHex}  ClashBox-Enhanced-v2.2.0-unsigned.hap\n\`\`\``;
  const chosen = releaseHelper.selectPreferredReleaseAsset(assets, body);
  assert.equal(chosen.name, 'ClashBox-Enhanced-v2.2.0-unsigned.hap');
  assert.equal(chosen.size, 137447920);
  assert.equal(chosen.sha256, sampleHex);

  const formatted = releaseHelper.formatReleaseBodyForDisplay(body);
  assert.ok(formatted.includes('【新特性】'));
  assert.ok(formatted.includes('• 修复 主页 IPPure 问题'));
  assert.ok(!formatted.includes('SHA-256'));
  assert.ok(!formatted.includes('安装包说明'));
});

test('isNewerAppVersion compares semantic versions accurately', () => {
  assert.equal(releaseHelper.isNewerAppVersion('v2.3.0', '2.2.0'), true);
  assert.equal(releaseHelper.isNewerAppVersion('v2.2.1', '2.2.0'), true);
  assert.equal(releaseHelper.isNewerAppVersion('v2.2.0', '2.2.0'), false);
  assert.equal(releaseHelper.isNewerAppVersion('v2.1.0', '2.2.0'), false);
});

test('parseGithubReleasesAtom and parseExpandedAssetsHtml work as rate-limit-free fallback', () => {
  const sampleHex = 'bf2a9eed46d0369d2b3e1dd2e25e4d83788ce0dd550e467e7ef29e7e465e379f';
  const atomXml = `<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <updated>2026-12-26T09:18:27Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/ykandbl/ClashBox-Enhanced/releases/tag/v2.2.0"/>
    <title>ClashBox Enhanced 2.2.0</title>
    <content type="html">&lt;h2&gt;2.2.0 · 2026-12-26&lt;/h2&gt;&lt;h3&gt;内核优化&lt;/h3&gt;&lt;ul&gt;&lt;li&gt;升级 &lt;code&gt;mihomo&lt;/code&gt;&lt;/li&gt;&lt;/ul&gt;&lt;hr&gt;&lt;h3&gt;SHA-256&lt;/h3&gt;&lt;pre&gt;${sampleHex}  ClashBox-Enhanced-v2.2.0-unsigned.hap&lt;/pre&gt;</content>
  </entry>
</feed>`;
  const parsed = releaseHelper.parseGithubReleasesAtom(atomXml);
  assert.ok(parsed);
  assert.equal(parsed.tagName, 'v2.2.0');
  assert.equal(parsed.name, 'ClashBox Enhanced 2.2.0');
  assert.equal(parsed.publishedAt, '2026-12-26T09:18:27Z');
  const formatted = releaseHelper.formatReleaseBodyForDisplay(parsed.body);
  assert.ok(formatted.includes('【内核优化】'));
  assert.ok(formatted.includes('• 升级 mihomo'));
  assert.ok(!formatted.includes('SHA-256'));

  const expandedHtml = `
    <a href="/ykandbl/ClashBox-Enhanced/releases/download/v2.2.0/ClashBox-Enhanced-v2.2.0-unsigned.hap">hap</a>
    <span>sha256:${sampleHex}</span><span>131 MB</span>
    <a href="/ykandbl/ClashBox-Enhanced/releases/download/v2.2.0/ClashBox-Enhanced-v2.2.0-unsigned.hap.gz">gz</a>
    <span>46.7 MB</span>`;
  const assets = releaseHelper.parseExpandedAssetsHtml(expandedHtml);
  assert.equal(assets.length, 2);
  const chosen = releaseHelper.selectPreferredReleaseAsset(assets, parsed.body);
  assert.equal(chosen.name, 'ClashBox-Enhanced-v2.2.0-unsigned.hap');
  assert.equal(chosen.sha256, sampleHex);
  assert.ok(chosen.size > 130 * 1024 * 1024);
});

test('sumReleaseDownloads and parseShieldsDownloadCount compute real total release downloads', () => {
  const stats = releaseHelper.sumReleaseDownloads([
    { tag_name: 'v2.2.0', draft: false, assets: [{ download_count: 448 }, { download_count: 15 }] },
    { tag_name: 'v2.1.0', draft: false, assets: [{ download_count: 552 }, { download_count: 89 }] },
    { tag_name: 'v2.0.0', draft: false, assets: [{ download_count: 181 }] },
    { tag_name: 'v9.9.9-draft', draft: true, assets: [{ download_count: 9999 }] }
  ], '2.2.0');
  assert.equal(stats.totalDownloads, 1285);
  assert.equal(stats.latestReleaseDownloads, 463);
  assert.equal(stats.displayText, '1,285');
  assert.equal(stats.isApproximate, false);

  assert.equal(releaseHelper.parseShieldsDownloadCount('{"label":"downloads","value":"1.3k"}'), '1.3k');
  assert.equal(releaseHelper.parseShieldsDownloadCount('{"message":"invalid"}'), '');
});

test('extractQuickRegionFilters returns sorted region chips present in current group', () => {
  const nodes = [
    { name: '🇭🇰 香港 BGP 1', type: 'Trojan' },
    { name: '🇭🇰 香港 BGP 2', type: 'Trojan' },
    { name: '🇺🇸 美国专线 1', type: 'Trojan' },
    { name: '🇺🇸 美国专线 2', type: 'Trojan' },
    { name: '🇺🇸 美国专线 3', type: 'Trojan' },
    { name: 'JP-Tokyo-01', type: 'Vmess' }
  ];
  const chips = safeguard.extractQuickRegionFilters(nodes, 8);
  assert.equal(chips.length, 3);
  assert.equal(chips[0].label, '美国');
  assert.equal(chips[0].query, '美国');
  assert.equal(chips[0].count, 3);
  assert.equal(chips[1].label, '香港');
  assert.equal(chips[1].count, 2);
  assert.equal(chips[2].label, '日本');
  assert.equal(chips[2].query, 'JP');
  assert.equal(chips[2].count, 1);
  // Every generated chip query must actually match filterProxyItemsByQuery
  for (const chip of chips) {
    assert.ok(safeguard.filterProxyItemsByQuery(nodes, chip.query).length >= 1);
  }
});

test('shouldSyncBundledGeoFile skips normal cold starts and preserves user-updated Geo files', () => {
  assert.equal(safeguard.shouldSyncBundledGeoFile(false, 0, 2020200, 2020200, false), true);
  assert.equal(safeguard.shouldSyncBundledGeoFile(true, 0, 2020200, 2020200, false), true);
  assert.equal(safeguard.shouldSyncBundledGeoFile(true, 8595934, 2020200, 2020200, false), false);
  assert.equal(safeguard.shouldSyncBundledGeoFile(true, 8595934, 2020100, 2020200, false), true);
  assert.equal(safeguard.shouldSyncBundledGeoFile(true, 8595934, 2020100, 2020200, true), false);
});

test('filterAvailableProxyItems and pickFastestProxyItem respect latency, query, and info-node filter', () => {
  const nodes = [
    { name: '剩余流量：200GB', type: 'Trojan', latency: 50 },
    { name: '🇭🇰 香港 01', type: 'Trojan', latency: -1 },
    { name: '🇭🇰 香港 02', type: 'Trojan', latency: 185 },
    { name: '🇭🇰 香港 03', type: 'Trojan', latency: 0 },
    { name: '🇯🇵 日本 01', type: 'Trojan', latency: 120 },
    { name: '🇺🇸 美国 01', type: 'Vmess', latency: 260 }
  ];
  assert.equal(safeguard.filterAvailableProxyItems(nodes, false).length, 6);
  assert.deepEqual(
    safeguard.filterAvailableProxyItems(nodes, true).map(n => n.name),
    ['剩余流量：200GB', '🇭🇰 香港 02', '🇯🇵 日本 01', '🇺🇸 美国 01']
  );
  // Global fastest skips info node (50ms) and picks 日本 01 (120ms)
  assert.equal(safeguard.pickFastestProxyItem(nodes).name, '🇯🇵 日本 01');
  // Scoped to 香港 picks 香港 02 (185ms)
  assert.equal(safeguard.pickFastestProxyItem(nodes, '香港').name, '🇭🇰 香港 02');
  // Scoped to unmatched or all-timeout returns null
  assert.equal(safeguard.pickFastestProxyItem(nodes, '德国'), null);
});

test('QuickRuleHelpers extracts targets, deduplicates upserts, parses runtime.yaml and matches domains', () => {
  const domainTarget = quickRules.extractQuickRuleTarget('api.openai.com:443', '1.2.3.4');
  assert.equal(domainTarget.ruleType, 'DOMAIN-SUFFIX');
  assert.equal(domainTarget.value, 'api.openai.com');
  assert.equal(quickRules.buildQuickRuleLine(domainTarget, 'MATCH'), 'DOMAIN-SUFFIX,api.openai.com,MATCH');

  const ipv4Target = quickRules.extractQuickRuleTarget('', '8.8.8.8:443');
  assert.equal(ipv4Target.ruleType, 'IP-CIDR');
  assert.equal(quickRules.buildQuickRuleLine(ipv4Target, 'DIRECT'), 'IP-CIDR,8.8.8.8/32,DIRECT,no-resolve');

  const ipv6Target = quickRules.extractQuickRuleTarget('[2001:4860:4860::8888]:443', '');
  assert.equal(ipv6Target.ruleType, 'IP-CIDR6');
  assert.equal(quickRules.buildQuickRuleLine(ipv6Target, 'REJECT'), 'IP-CIDR6,2001:4860:4860::8888/128,REJECT,no-resolve');

  const added = quickRules.upsertQuickRuleInList(['DOMAIN-SUFFIX,baidu.com,DIRECT'], 'DOMAIN-SUFFIX,openai.com,MATCH');
  assert.equal(added.replaced, false);
  assert.equal(added.rules.length, 2);

  const replaced = quickRules.upsertQuickRuleInList(added.rules, 'DOMAIN-SUFFIX,openai.com,DIRECT');
  assert.equal(replaced.replaced, true);
  assert.equal(replaced.rules.length, 2);
  assert.ok(replaced.rules.includes('DOMAIN-SUFFIX,openai.com,DIRECT'));
  assert.ok(!replaced.rules.includes('DOMAIN-SUFFIX,openai.com,MATCH'));

  const sampleYaml = [
    'port: 7890',
    'rules:',
    '  - IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
    '  - DOMAIN-SUFFIX,openai.com,Proxy',
    '  - DOMAIN-KEYWORD,ads,REJECT',
    '  - MATCH,Proxy',
    'dns:',
    '  enable: true'
  ].join('\n');
  const parsed = quickRules.parseRuntimeRulesFromYaml(sampleYaml);
  assert.equal(parsed.length, 4);
  assert.equal(parsed[1].category, 'proxy');
  assert.equal(parsed[2].category, 'reject');
  assert.equal(quickRules.filterParsedRules(parsed, 'chat.openai.com', 'all').length, 1);
  assert.equal(quickRules.filterParsedRules(parsed, '', 'direct').length, 1);
  assert.equal(quickRules.filterParsedRules(parsed, '', 'reject').length, 1);
});

test('FormCardConstant BUNDLE_NAME matches AppScope/app.json5 bundleName', () => {
  const appJson = JSON.parse(fs.readFileSync(path.join(root, 'AppScope/app.json5'), 'utf8'));
  assert.equal(cardConst.BUNDLE_NAME, appJson.app.bundleName);
});

test('API 17-25 cold-start, keepalive, and Settings Back-button crash guards remain intact', () => {
  const topBuilder = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/Settings/TopBuilder.ets'), 'utf8');
  assert.ok(!/@Prop\s+pathStack\s*:\s*NavPathStack/.test(topBuilder), 'TopBuilder must not @Prop-clone NavPathStack');

  const immersive = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/utils/ImmersiveMaterialUtil.ets'), 'utf8');
  assert.ok(!/^\s*import\s+\{\s*uiMaterial\s*\}/m.test(immersive), 'ImmersiveMaterialUtil must not statically import API 26 uiMaterial');
  assert.ok(immersive.includes("import('./ImmersiveMaterialApi26')"), 'ImmersiveMaterialUtil must dynamically load API 26 helper');

  const holding = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/utils/HoldingHandleUtil.ets'), 'utf8');
  assert.ok(!/=\s*motion\.HoldingHandStatus\./.test(holding), 'HoldingHandleUtil must not access API 20 HoldingHandStatus at module load');

  const bgDown = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/utils/BackgroundDownService.ets'), 'utf8');
  assert.ok(bgDown.includes('sdkApiVersion < 20'), 'BackgroundDownService must guard API 20 getAllContinuousTasks');
});

test('VPN stability, zero-ACL, memory control, and new utilities guards remain intact', () => {
  const modJson = fs.readFileSync(path.join(root, 'entry/src/main/module.json5'), 'utf8');
  assert.ok(!modJson.includes('USE_FRAUD_APP_PICKER'), 'Default HAP must remain zero restricted ACL');
  assert.ok(!modJson.includes('KEEP_BACKGROUND_RUNNING_SYSTEM'), 'Default HAP must remain zero restricted ACL');
  assert.ok(modJson.includes('ohos.permission.GET_WIFI_INFO'), 'Trusted Wi-Fi requires normal GET_WIFI_INFO permission');

  const vpnAbility = fs.readFileSync(path.join(root, 'entry/src/main/ets/entryability/ClashVpnAbility.ets'), 'utf8');
  assert.ok(vpnAbility.includes('onConnect('), 'ClashVpnAbility must implement onConnect for oom_score_adj binding');
  assert.ok(vpnAbility.includes('onMemoryLevel'), 'ClashVpnAbility must respond to memory pressure');

  const entryAbility = fs.readFileSync(path.join(root, 'entry/src/main/ets/entryability/EntryAbility.ets'), 'utf8');
  assert.ok(entryAbility.includes('onMemoryLevel('), 'EntryAbility must implement onMemoryLevel');
  assert.ok(entryAbility.includes('isInFreeWindowMode'), 'EntryAbility must handle freeform window avoidance');

  const codeEditor = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/Common/CodeEditor.ets'), 'utf8');
  assert.ok(codeEditor.includes('terminateRenderProcess'), 'CodeEditor must release ArkWeb render process on disappear');

  const libLinux = fs.readFileSync(path.join(root, 'proxy_core/src/flclash/lib_linux.go'), 'utf8');
  assert.ok(libLinux.includes('BindSocketToPhysicalNet'), 'Go socket hook must prefer native OH_NetConn_BindSocket');
  assert.ok(libLinux.includes('startTunWatchdog'), 'Go TUN startup must launch TUN stall watchdog');

  const routeMap = fs.readFileSync(path.join(root, 'entry/src/main/resources/base/profile/route_map.json'), 'utf8');
  assert.ok(routeMap.includes('"rule_test"'), 'route_map must register rule_test');
  assert.ok(routeMap.includes('"service_unlock"'), 'route_map must register service_unlock');
  assert.ok(routeMap.includes('"traffic_stats"'), 'route_map must register traffic_stats');
  assert.ok(routeMap.includes('"JsOverride"'), 'route_map must register JsOverride');

  const backupUtil = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/utils/BackupRestoreUtil.ets'), 'utf8');
  assert.ok(backupUtil.includes('exportLocalZip') && backupUtil.includes('importLocalZip'), 'BackupRestoreUtil must support local ZIP backup/restore');

  const configAdd = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/Configuration/ConfigAdd.ets'), 'utf8');
  assert.ok(configAdd.includes('importFromAlbumQR') && configAdd.includes('detectBarcode.decode'), 'ConfigAdd must support album QR decode');
});

test('isUsablePhysicalIpv6 accepts global IPv6 and rejects link-local, loopback, and TUN prefix', () => {
  assert.equal(safeguard.isUsablePhysicalIpv6('240e:390:1234::1'), true);
  assert.equal(safeguard.isUsablePhysicalIpv6('2001:da8:200::8'), true);
  assert.equal(safeguard.isUsablePhysicalIpv6('fe80::1'), false);
  assert.equal(safeguard.isUsablePhysicalIpv6('::1'), false);
  assert.equal(safeguard.isUsablePhysicalIpv6('::'), false);
  assert.equal(safeguard.isUsablePhysicalIpv6('fdfe:dcba:9876::1'), false);
  assert.equal(safeguard.isUsablePhysicalIpv6('192.168.1.1'), false);
  assert.equal(safeguard.isUsablePhysicalIpv6(''), false);
});

test('formatReleaseBodyForDisplay strips blockquotes and 安装包说明 without horizontal rule', () => {
  const body = '## 2.5.0\n\n> 支持 HarmonyOS 5.0.5 ~ 7.0\n\n### 修复\n- **修复** IPv6\n\n### 安装包说明\n未签名包\n\n### SHA-256\nabcd';
  const formatted = releaseHelper.formatReleaseBodyForDisplay(body);
  assert.ok(!formatted.includes('> 支持'));
  assert.ok(formatted.includes('支持 HarmonyOS 5.0.5 ~ 7.0'));
  assert.ok(formatted.includes('【修复】'));
  assert.ok(!formatted.includes('安装包说明'));
  assert.ok(!formatted.includes('SHA-256'));
});

test('IPv6 end-to-end support and Issue #3/#4 regression guards remain intact', () => {
  const profileSrc = fs.readFileSync(path.join(root, 'proxy_core/src/main/ets/Profile.ets'), 'utf8');
  assert.ok(profileSrc.includes('runtimeDns["ipv6"] = enableIpv6'), 'Profile runtime DNS must follow enableIpv6');
  assert.ok(profileSrc.includes('2400:3200::1'), 'Profile runtime DNS must include IPv6 bootstrap servers when IPv6 is enabled');

  const vpnSvc = fs.readFileSync(path.join(root, 'proxy_core/src/main/ets/rpc/FlClashVpnService.ts'), 'utf8');
  assert.ok(vpnSvc.includes('dnsIpv6ServerAddress') && vpnSvc.includes('fdfe:dcba:9876::2'), 'FlClashVpnService must configure IPv6 DNS on vpn-tun when IPv6 is accepted');
  assert.ok(vpnSvc.includes('deviceInfo.sdkApiVersion >= 20'), 'FlClashVpnService must gate API 20 isExcludedRoute');

  const tunGo = fs.readFileSync(path.join(root, 'proxy_core/src/flclash/tun/tun.go'), 'utf8');
  assert.ok(tunGo.includes('DefaultDnsIpv6Address'), 'tun.go must hijack IPv6 DNS server address when IPv6 is enabled');

  const overwriteCommon = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/More/Overwrite/Common.ets'), 'utf8');
  assert.ok(overwriteCommon.includes('persistAndApplyOverwrite'), 'Overwrite toggles must persist and apply changes');

  const commonUi = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/Common/Common.ets'), 'utf8');
  assert.ok(commonUi.includes('.padding(param.padding ?? 15)'), 'BindSheetTitleCustomBuilder must preserve caller right padding when isSubPage=false');
});

console.log(`All ${passed} network safeguard tests passed.`);
