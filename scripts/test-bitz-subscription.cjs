#!/usr/bin/env node
// Runs production ArkTS subscription compatibility and atomic profile persistence logic with small Harmony adapters.
const fs = require('node:fs');
const fsp = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const ts = require('./resolve-typescript.cjs');
const yaml = require(path.join(root, 'oh_modules/yaml/dist/index.js'));
const quiet = { info() {}, warn() {}, error() {}, debug() {} };
const sdkUtil = {
  TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
  TextDecoder: { create() { return { decodeWithStream(bytes) { return new TextDecoder().decode(bytes); } }; } },
};
function loadSource(relative, adapters = {}) {
  const source = fs.readFileSync(path.join(root, relative), 'utf8').replace(/^@Concurrent\s*$/gm, '');
  const code = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports = {};
  vm.runInNewContext(code, {
    exports, console: quiet, setTimeout, clearTimeout, Buffer,
    require(name) {
      if (name === 'yaml') return yaml;
      if (name === '@kit.ArkTS') return { JSON, util: sdkUtil };
      if (name === '@kit.PerformanceAnalysisKit') return { hilog: quiet };
      if (Object.hasOwn(adapters, name)) return adapters[name];
      return {};
    },
  }, { filename: relative });
  return exports;
}

let responseFactory;
const requests = [];
const network = {
  http: {
    RequestMethod: { GET: 'GET' },
    HttpDataType: { STRING: 'STRING' },
    createHttp() {
      return {
        async request(url, options) {
          requests.push({ url, options });
          return responseFactory(url, options);
        },
        destroy() {},
      };
    },
  },
};

const compatibility = loadSource(
  'entry/src/main/ets/common/utils/SubscriptionCompatibilityService.ets',
  {
    '@kit.NetworkKit': network,
    'proxy_core/src/main/ets/models/Common': {
      SubscriptionInfo: {
        formHString: () => ({ state: 'unavailable', total: 0, upload: 0, download: 0, expire: 0 }),
        formConfigText: () => ({ state: 'unavailable', total: 0, upload: 0, download: 0, expire: 0 }),
      },
    },
  }
).default;

const tests = [];
function test(name, run) { tests.push({ name, run }); }
const stable = 'https://subscription.example/sub?token=fixture';
const valid = 'proxies:\n  - name: fixture\n    type: ss\n    server: example.com\n    port: 443\n    cipher: aes-128-gcm\n    password: fixture\n';

test('valid YAML subscription downloads and parses node count', async () => {
  responseFactory = () => ({ responseCode: 200, result: valid, header: {} });
  const result = await compatibility.download(' ' + stable + ' ');
  assert.equal(result.format, 'Clash YAML');
  assert.equal(result.proxyCount, 1);
});

test('valid JSON subscription is recognized', async () => {
  responseFactory = () => ({
    responseCode: 200,
    result: '{"proxies":[{"name":"fixture","type":"ss","server":"example.com","port":443}]}',
    header: {},
  });
  const result = await compatibility.download(stable);
  assert.equal(result.format, 'Clash JSON');
  assert.equal(result.proxyCount, 1);
});

test('base64 URI subscription is detected for core conversion', async () => {
  responseFactory = () => ({ responseCode: 200, result: 'c3M6Ly9maXh0dXJl', header: {} });
  const result = await compatibility.download(stable);
  assert.equal(result.format, 'URI/base64');
  assert.equal(result.content, 'c3M6Ly9maXh0dXJl');
});

for (const [name, response] of [
  ['HTTP rejection', { responseCode: 403, result: 'forbidden', header: {} }],
  ['HTML response', { responseCode: 200, result: '<!doctype html><html>challenge</html>', header: {} }],
  ['empty node list', { responseCode: 200, result: 'proxies: []', header: {} }],
  ['malformed YAML', { responseCode: 200, result: 'proxies: [invalid', header: {} }],
]) {
  test(name + ' is rejected before saving', async () => {
    responseFactory = () => response;
    await assert.rejects(compatibility.download(stable));
  });
}

test('secret redaction removes URLs and long tokens', () => {
  const token = 'a'.repeat(160);
  const reason = compatibility.sanitizeReason('request https://private.example/?token=fixture ' + token);
  assert.ok(!reason.includes('private.example') && !reason.includes(token));
});

test('provider-only subscriptions count providers instead of nested fields', () => {
  const yamlProviders = compatibility.inspectClashContent(
    'proxy-providers:\n  provider-a:\n    type: http\n    url: https://example.com/a\n' +
    '  provider-b:\n    type: file\n    path: ./b.yaml\n');
  assert.equal(yamlProviders.valid, true);
  assert.equal(yamlProviders.providerCount, 2);
  const jsonProviders = compatibility.inspectClashContent(
    '{"proxy-providers":{"provider-a":{"type":"http"},"provider-b":{"type":"file"}}}');
  assert.equal(jsonProviders.valid, true);
  assert.equal(jsonProviders.providerCount, 2);
});

test('YAML subscriptions with duplicate keys or anchors are accepted like Mihomo core', async () => {
  const duplicateKeyYaml =
    'port: 7890\nport: 7890\ndns:\n  enable: true\n  enable: false\n' +
    'proxies:\n  - name: dup-node\n    type: vmess\n    server: example.com\n    port: 443\n    tls: true\n    tls: true\n';
  responseFactory = () => ({ responseCode: 200, result: duplicateKeyYaml, header: {} });
  const result = await compatibility.download(stable);
  assert.equal(result.format, 'Clash YAML');
  assert.equal(result.proxyCount, 1);
});

test('download falls back to local proxy when direct request fails and VPN is active', async () => {
  requests.length = 0;
  responseFactory = (_url, options) => {
    if (!options.usingProxy) {
      throw new Error('connect timeout');
    }
    return { responseCode: 200, result: valid, header: {} };
  };
  const result = await compatibility.download(stable, {
    preferredUserAgent: 'CustomClashUA/2.0',
    useProxy: true,
    mixedPort: 7899,
  });
  assert.equal(result.format, 'Clash YAML');
  assert.equal(result.proxyCount, 1);
  // First attempt direct with preferred UA, second attempt immediately switches to local proxy.
  assert.equal(requests.length, 2);
  assert.equal(requests[0].options.header['User-Agent'], 'CustomClashUA/2.0');
  assert.equal(requests[0].options.usingProxy, undefined);
  assert.equal(requests[1].options.usingProxy.host, '127.0.0.1');
  assert.equal(requests[1].options.usingProxy.port, 7899);
  assert.equal(requests[1].options.usingProxy.exclusionList.length, 0);
});

test('extractSubscriptionFromClipboardText handles clash:// deep links, bare URLs, and Chinese share messages', () => {
  const deep = compatibility.extractSubscriptionFromClipboardText(
    'clash://install-config?url=https%3A%2F%2Fsub.example.com%2Fapi%2Fv1%3Ftoken%3Dabc&name=%E6%B5%8B%E8%AF%95%E6%9C%BA%E5%9C%BA'
  );
  assert.equal(deep.url, 'https://sub.example.com/api/v1?token=abc');
  assert.equal(deep.name, '测试机场');

  const mixed = compatibility.extractSubscriptionFromClipboardText(
    '订阅地址：https://panel.example.org/link/xyz?clash=1，请妥善保管！'
  );
  assert.equal(mixed.url, 'https://panel.example.org/link/xyz?clash=1');
  assert.equal(mixed.name, 'panel.example.org');

  const withHash = compatibility.extractSubscriptionFromClipboardText(
    'https://sub.example.net/download?t=9#MyAirport'
  );
  assert.equal(withHash.url, 'https://sub.example.net/download?t=9#MyAirport');
  assert.equal(withHash.name, 'MyAirport');

  assert.equal(compatibility.extractSubscriptionFromClipboardText('只是一段普通文字'), null);
});

test('normalizeSubscriptionUrl unwraps clash://install-config and stripFlagQueryParam preserves token', () => {
  const wrapped = 'clash://install-config?url=https%3A%2F%2Fsub.example%2Fapi%3Ftoken%3Dabc123%26flag%3Dclash';
  assert.equal(
    compatibility.normalizeSubscriptionUrl(wrapped),
    'https://sub.example/api?token=abc123&flag=clash'
  );
  assert.equal(
    compatibility.stripFlagQueryParam('https://sub.example/api?token=abc123&flag=clash&type=1#node'),
    'https://sub.example/api?token=abc123&type=1#node'
  );
  assert.equal(
    compatibility.stripFlagQueryParam('https://sub.example/api?flag=clash'),
    'https://sub.example/api'
  );
});

(async () => {
  const tempDir = await fsp.mkdtemp(path.join(os.tmpdir(), 'vpn-sub-regression-'));
  const handles = new Map();
  let rejectWrite = false;
  const adapter = {
    OpenMode: { CREATE: 1, READ_WRITE: 2, TRUNC: 4 },
    AccessModeType: { EXIST: 0 },
    async open(filename) { const h = await fsp.open(filename, 'w+'); handles.set(h.fd, h); return { fd: h.fd }; },
    async write(fd, buffer) { if (rejectWrite) throw new Error('fixture write failure'); await handles.get(fd).write(Buffer.from(buffer)); },
    async fsync(fd) { await handles.get(fd).sync(); },
    async close(fd) { const h = handles.get(fd); handles.delete(fd); await h.close(); },
    async access(filename) { try { await fsp.access(filename); return true; } catch { return false; } },
    readText: filename => fsp.readFile(filename, 'utf8'),
    rename: fsp.rename,
    unlink: fsp.unlink,
  };
  const profilePath = path.join(tempDir, 'config.yaml');
  const { Profile } = loadSource('proxy_core/src/main/ets/Profile.ets', {
    '@ohos.file.fs': { default: adapter },
    './appPath': { getProfilePath: async () => profilePath, getProfileDir: async () => tempDir },
  });
  const profile = new Profile(1, stable);
  test('changed configuration validates before atomic replacement', async () => {
    await fsp.writeFile(profilePath, 'previous');
    const changed = await profile.saveIfChanged(valid, async temporary => {
      assert.notEqual(temporary, profilePath);
      assert.equal(await fsp.readFile(profilePath, 'utf8'), 'previous');
      assert.equal(await fsp.readFile(temporary, 'utf8'), valid);
      return '';
    });
    assert.equal(changed, true);
    assert.equal(await fsp.readFile(profilePath, 'utf8'), valid);
  });
  test('unchanged configuration skips validation, file write and reload signal', async () => {
    const before = (await fsp.stat(profilePath)).mtimeMs;
    profile.lastUpdateDate = 1;
    assert.equal(await profile.saveIfChanged(valid, async () => { throw new Error('must not validate unchanged content'); }), false);
    assert.equal((await fsp.stat(profilePath)).mtimeMs, before);
    assert.ok(profile.lastUpdateDate > 1);
  });
  test('core validation failure preserves bytes and last successful date', async () => {
    const date = profile.lastUpdateDate;
    await assert.rejects(profile.saveIfChanged('proxies: []', async () => 'fixture invalid core config'));
    assert.equal(await fsp.readFile(profilePath, 'utf8'), valid);
    assert.equal(profile.lastUpdateDate, date);
    assert.deepEqual(await fsp.readdir(tempDir), ['config.yaml']);
  });
  test('disk write failure preserves old configuration and cleans temporary file', async () => {
    rejectWrite = true;
    await assert.rejects(profile.saveIfChanged('new data', async () => ''));
    rejectWrite = false;
    assert.equal(await fsp.readFile(profilePath, 'utf8'), valid);
    assert.deepEqual(await fsp.readdir(tempDir), ['config.yaml']);
  });
  try {
    for (const { name, run } of tests) { await run(); console.log('PASS  ' + name); }
    console.log(`${tests.length} subscription regression tests passed`);
  } finally {
    for (const handle of handles.values()) await handle.close();
    await fsp.rm(tempDir, { recursive: true, force: true });
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
