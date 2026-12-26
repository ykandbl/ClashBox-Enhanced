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

console.log(`All ${passed} network safeguard tests passed.`);
