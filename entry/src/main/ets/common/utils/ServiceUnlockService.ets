import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xA003;
const TAG = 'ServiceUnlockService';
const REQUEST_TIMEOUT_MS = 9000;
const CONCURRENCY = 3;

export type UnlockStatus = 'idle' | 'testing' | 'unlocked' | 'restricted' | 'blocked' | 'timeout' | 'failed';
export type ServiceCategory = 'ai' | 'streaming' | 'common';

export interface ServiceUnlockTarget {
  id: string;
  name: string;
  category: ServiceCategory;
  desc: string;
}

export interface ServiceUnlockResult {
  id: string;
  status: UnlockStatus;
  region: string;
  detail: string;
  latencyMs: number;
  checkedAt: number;
}

interface HttpProbeReply {
  code: number;
  body: string;
  location: string;
  latencyMs: number;
  timedOut: boolean;
  error: string;
}

export const SERVICE_UNLOCK_TARGETS: ServiceUnlockTarget[] = [
  { id: 'chatgpt', name: 'ChatGPT', category: 'ai', desc: 'OpenAI Web & 地区识别' },
  { id: 'claude', name: 'Claude', category: 'ai', desc: 'Anthropic 服务可用性' },
  { id: 'gemini', name: 'Gemini', category: 'ai', desc: 'Google AI 可用性与地区' },
  { id: 'youtube', name: 'YouTube', category: 'streaming', desc: 'Premium 可用性与地区' },
  { id: 'netflix', name: 'Netflix', category: 'streaming', desc: '非自制剧完整解锁检测' },
  { id: 'disney', name: 'Disney+', category: 'streaming', desc: '区域支持与流媒体可用性' },
  { id: 'tiktok', name: 'TikTok', category: 'streaming', desc: '国际版地区识别' },
  { id: 'spotify', name: 'Spotify', category: 'streaming', desc: '音乐流媒体可用性' },
  { id: 'google', name: 'Google', category: 'common', desc: '基础外网连通性与延迟' },
  { id: 'github', name: 'GitHub', category: 'common', desc: '代码托管与 Release 连通性' }
];

const BROWSER_UA =
  'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36';

function extractHeaderLocation(header: Object | undefined): string {
  if (!header) return '';
  const record = header as Record<string, Object>;
  const keys = Object.keys(record);
  for (const key of keys) {
    if (key.toLowerCase() === 'location') {
      const val = record[key];
      return typeof val === 'string' ? val : `${val ?? ''}`;
    }
  }
  return '';
}

function buildProxyOption(useProxy: boolean, mixedPort: number): boolean | http.HttpProxy {
  if (!useProxy) return false;
  const port = mixedPort > 0 && mixedPort <= 65535 ? mixedPort : 7890;
  return {
    host: '127.0.0.1',
    port: port,
    exclusionList: []
  };
}

async function httpProbe(
  url: string,
  useProxy: boolean,
  mixedPort: number,
  extraHeaders?: Record<string, string>,
  maxBodyChars: number = 24000
): Promise<HttpProbeReply> {
  const client = http.createHttp();
  const startedAt = Date.now();
  try {
    const headers: Record<string, string> = {
      'User-Agent': BROWSER_UA,
      'Accept-Language': 'en-US,en;q=0.9'
    };
    if (extraHeaders) {
      for (const k of Object.keys(extraHeaders)) {
        headers[k] = extraHeaders[k];
      }
    }
    const resp = await client.request(url, {
      method: http.RequestMethod.GET,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: REQUEST_TIMEOUT_MS,
      readTimeout: REQUEST_TIMEOUT_MS,
      usingProxy: buildProxyOption(useProxy, mixedPort)
    });
    const latencyMs = Math.max(1, Date.now() - startedAt);
    const raw = typeof resp.result === 'string' ? resp.result : `${resp.result ?? ''}`;
    const body = raw.length > maxBodyChars ? raw.substring(0, maxBodyChars) : raw;
    return {
      code: resp.responseCode,
      body: body,
      location: extractHeaderLocation(resp.header),
      latencyMs: latencyMs,
      timedOut: false,
      error: ''
    };
  } catch (err) {
    const latencyMs = Math.max(1, Date.now() - startedAt);
    const msg = `${(err as Error)?.message ?? JSON.stringify(err)}`;
    const timedOut = msg.toLowerCase().includes('timeout') || msg.includes('2300028');
    return {
      code: 0,
      body: '',
      location: '',
      latencyMs: latencyMs,
      timedOut: timedOut,
      error: msg
    };
  } finally {
    client.destroy();
  }
}

function makeFailResult(id: string, reply: HttpProbeReply): ServiceUnlockResult {
  return {
    id,
    status: reply.timedOut ? 'timeout' : 'failed',
    region: '',
    detail: reply.timedOut ? '请求超时' : '网络不可达',
    latencyMs: reply.latencyMs,
    checkedAt: Date.now()
  };
}

function parseTraceField(body: string, key: string): string {
  const lines = body.split('\n');
  const prefix = `${key}=`;
  for (const line of lines) {
    if (line.startsWith(prefix)) {
      return line.substring(prefix.length).trim();
    }
  }
  return '';
}

async function probeChatGPT(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const trace = await httpProbe('https://chatgpt.com/cdn-cgi/trace', useProxy, mixedPort);
  if (trace.code === 0) return makeFailResult('chatgpt', trace);
  const loc = parseTraceField(trace.body, 'loc').toUpperCase();
  const blockedRegions = ['CN', 'HK', 'MO', 'RU', 'BY', 'KP', 'IR', 'SY', 'CU'];
  if (loc && blockedRegions.includes(loc)) {
    return {
      id: 'chatgpt',
      status: 'blocked',
      region: loc,
      detail: `地区受限 (${loc})`,
      latencyMs: trace.latencyMs,
      checkedAt: Date.now()
    };
  }
  const web = await httpProbe('https://chatgpt.com/', useProxy, mixedPort);
  if (web.code === 0) return makeFailResult('chatgpt', web);
  const lower = web.body.toLowerCase();
  if (web.code === 403 || lower.includes('unsupported_country') || lower.includes('not available in your country')) {
    return {
      id: 'chatgpt',
      status: lower.includes('country') ? 'blocked' : 'restricted',
      region: loc,
      detail: lower.includes('country') ? '当前出口地区不支持' : '风控拦截 (403)',
      latencyMs: web.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (web.code >= 200 && web.code < 400) {
    return {
      id: 'chatgpt',
      status: 'unlocked',
      region: loc || '可用',
      detail: loc ? `已解锁 · ${loc}` : '可正常访问',
      latencyMs: web.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'chatgpt',
    status: 'restricted',
    region: loc,
    detail: `HTTP ${web.code}`,
    latencyMs: web.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeClaude(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const trace = await httpProbe('https://claude.ai/cdn-cgi/trace', useProxy, mixedPort);
  if (trace.code === 0) return makeFailResult('claude', trace);
  const loc = parseTraceField(trace.body, 'loc').toUpperCase();
  const unsupported = ['CN', 'HK', 'MO', 'RU', 'BY', 'KP', 'IR', 'SY', 'CU'];
  if (loc && unsupported.includes(loc)) {
    return {
      id: 'claude',
      status: 'blocked',
      region: loc,
      detail: `地区不支持 (${loc})`,
      latencyMs: trace.latencyMs,
      checkedAt: Date.now()
    };
  }
  const page = await httpProbe('https://claude.ai/login', useProxy, mixedPort);
  if (page.code === 0) return makeFailResult('claude', page);
  const lower = page.body.toLowerCase();
  if (lower.includes('app unavailable') || lower.includes('not available in your country')) {
    return {
      id: 'claude',
      status: 'blocked',
      region: loc,
      detail: '地区不可用',
      latencyMs: page.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (page.code >= 200 && page.code < 400) {
    return {
      id: 'claude',
      status: 'unlocked',
      region: loc || '可用',
      detail: loc ? `已解锁 · ${loc}` : '可访问登录页',
      latencyMs: page.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'claude',
    status: 'restricted',
    region: loc,
    detail: page.code === 403 ? 'Cloudflare 风控 (403)' : `HTTP ${page.code}`,
    latencyMs: page.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeGemini(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const resp = await httpProbe('https://gemini.google.com/', useProxy, mixedPort);
  if (resp.code === 0) return makeFailResult('gemini', resp);
  const regionMatch = resp.body.match(/,2,1,200,"([A-Z]{2,3})"/);
  const region = regionMatch ? regionMatch[1] : '';
  const unavailable = resp.body.includes('45631641,null,true') === false &&
    (resp.body.toLowerCase().includes('not available in your country') || resp.code === 403 || resp.code === 451);
  if (unavailable) {
    return {
      id: 'gemini',
      status: 'blocked',
      region,
      detail: region ? `地区受限 (${region})` : '当前地区不可用',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (resp.code >= 200 && resp.code < 400) {
    return {
      id: 'gemini',
      status: 'unlocked',
      region: region || '可用',
      detail: region ? `已解锁 · ${region}` : '可正常访问',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'gemini',
    status: 'restricted',
    region,
    detail: `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeYouTube(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const resp = await httpProbe('https://www.youtube.com/premium', useProxy, mixedPort);
  if (resp.code === 0) return makeFailResult('youtube', resp);
  const match = resp.body.match(/"countryCode":"([A-Z]{2})"/);
  const region = match ? match[1] : '';
  if (resp.body.includes('YouTube Premium is not available in your country')) {
    return {
      id: 'youtube',
      status: 'restricted',
      region,
      detail: region ? `无 Premium (${region})` : '当前地区不支持 Premium',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (resp.code >= 200 && resp.code < 400) {
    return {
      id: 'youtube',
      status: 'unlocked',
      region: region || '可用',
      detail: region ? `Premium 可用 · ${region}` : '正常访问',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'youtube',
    status: 'restricted',
    region,
    detail: `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeNetflix(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  // 70143836 (Breaking Bad) 是经典的非自制剧检测条目
  const resp = await httpProbe('https://www.netflix.com/title/70143836', useProxy, mixedPort);
  if (resp.code === 0) return makeFailResult('netflix', resp);
  const locMatch = resp.location.match(/netflix\.com\/([a-z]{2})(?:-en)?\//i) ||
    resp.body.match(/"country":"([A-Z]{2})"/);
  const region = locMatch ? locMatch[1].toUpperCase() : '';
  if (resp.code === 200) {
    return {
      id: 'netflix',
      status: 'unlocked',
      region: region || '完整解锁',
      detail: region ? `完整解锁 · ${region}` : '完整解锁（含非自制剧）',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (resp.code === 404) {
    // 再试一部自制剧 (80018499) 区分「仅自制剧」和「完全受限」
    const orig = await httpProbe('https://www.netflix.com/title/80018499', useProxy, mixedPort);
    if (orig.code === 200) {
      return {
        id: 'netflix',
        status: 'restricted',
        region,
        detail: '仅解锁自制剧',
        latencyMs: resp.latencyMs,
        checkedAt: Date.now()
      };
    }
    return {
      id: 'netflix',
      status: 'blocked',
      region,
      detail: '地区不可用',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'netflix',
    status: resp.code === 403 ? 'blocked' : 'restricted',
    region,
    detail: resp.code === 403 ? '出口 IP 被拦截 (403)' : `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeDisney(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const resp = await httpProbe('https://www.disneyplus.com/', useProxy, mixedPort);
  if (resp.code === 0) return makeFailResult('disney', resp);
  const lower = resp.body.toLowerCase();
  const regionMatch = resp.location.match(/disneyplus\.com\/([a-z]{2}-[a-z]{2})/i);
  const region = regionMatch ? regionMatch[1].split('-')[1].toUpperCase() : '';
  if (resp.code === 403 || lower.includes('unavailable in your region') || lower.includes('not available in your region')) {
    return {
      id: 'disney',
      status: 'blocked',
      region,
      detail: '地区受限或被拦截',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (resp.code >= 200 && resp.code < 400) {
    return {
      id: 'disney',
      status: 'unlocked',
      region: region || '可用',
      detail: region ? `已解锁 · ${region}` : '可正常访问',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'disney',
    status: 'restricted',
    region,
    detail: `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeTikTok(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const resp = await httpProbe('https://www.tiktok.com/api/v1/web-cookie-privacy/config?appId=1988', useProxy, mixedPort);
  if (resp.code === 0) return makeFailResult('tiktok', resp);
  const regionMatch = resp.body.match(/"region"\s*:\s*"([A-Z]{2})"/i);
  const region = regionMatch ? regionMatch[1].toUpperCase() : '';
  if (region && region !== 'CN' && region !== 'HK') {
    return {
      id: 'tiktok',
      status: 'unlocked',
      region,
      detail: `已解锁 · ${region}`,
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (resp.code === 403 || region === 'CN' || region === 'HK') {
    return {
      id: 'tiktok',
      status: 'blocked',
      region,
      detail: region ? `地区不可用 (${region})` : '被拦截 (403)',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'tiktok',
    status: resp.code >= 200 && resp.code < 400 ? 'unlocked' : 'restricted',
    region: region || '',
    detail: resp.code >= 200 && resp.code < 400 ? '可连通' : `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeSpotify(useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const resp = await httpProbe('https://open.spotify.com/', useProxy, mixedPort);
  if (resp.code === 0) return makeFailResult('spotify', resp);
  const marketMatch = resp.body.match(/"market"\s*:\s*"([A-Z]{2})"/);
  const region = marketMatch ? marketMatch[1] : '';
  if (resp.code === 403 || resp.body.toLowerCase().includes('not available in your country')) {
    return {
      id: 'spotify',
      status: 'blocked',
      region,
      detail: '地区不支持',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  if (resp.code >= 200 && resp.code < 400) {
    return {
      id: 'spotify',
      status: 'unlocked',
      region: region || '可用',
      detail: region ? `已解锁 · ${region}` : '可正常访问',
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id: 'spotify',
    status: 'restricted',
    region,
    detail: `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

async function probeSimple(id: string, url: string, useProxy: boolean, mixedPort: number): Promise<ServiceUnlockResult> {
  const resp = await httpProbe(url, useProxy, mixedPort, undefined, 1024);
  if (resp.code === 0) return makeFailResult(id, resp);
  if (resp.code >= 200 && resp.code < 400) {
    return {
      id,
      status: 'unlocked',
      region: '连通',
      detail: `HTTP ${resp.code} · 连通正常`,
      latencyMs: resp.latencyMs,
      checkedAt: Date.now()
    };
  }
  return {
    id,
    status: 'restricted',
    region: '',
    detail: `HTTP ${resp.code}`,
    latencyMs: resp.latencyMs,
    checkedAt: Date.now()
  };
}

export async function probeSingleService(
  id: string,
  useProxy: boolean,
  mixedPort: number
): Promise<ServiceUnlockResult> {
  try {
    switch (id) {
      case 'chatgpt': return await probeChatGPT(useProxy, mixedPort);
      case 'claude': return await probeClaude(useProxy, mixedPort);
      case 'gemini': return await probeGemini(useProxy, mixedPort);
      case 'youtube': return await probeYouTube(useProxy, mixedPort);
      case 'netflix': return await probeNetflix(useProxy, mixedPort);
      case 'disney': return await probeDisney(useProxy, mixedPort);
      case 'tiktok': return await probeTikTok(useProxy, mixedPort);
      case 'spotify': return await probeSpotify(useProxy, mixedPort);
      case 'google': return await probeSimple('google', 'https://www.google.com/generate_204', useProxy, mixedPort);
      case 'github': return await probeSimple('github', 'https://github.com/', useProxy, mixedPort);
      default: return await probeSimple(id, 'https://www.google.com/generate_204', useProxy, mixedPort);
    }
  } catch (err) {
    hilog.warn(DOMAIN, TAG, `服务探测异常 id=${id}: ${JSON.stringify(err)}`);
    return {
      id,
      status: 'failed',
      region: '',
      detail: '探测异常',
      latencyMs: 0,
      checkedAt: Date.now()
    };
  }
}

export async function probeAllServices(
  targets: ServiceUnlockTarget[],
  useProxy: boolean,
  mixedPort: number,
  isCancelled: () => boolean,
  onProgress: (result: ServiceUnlockResult) => void
): Promise<void> {
  let cursor = 0;
  const worker = async (): Promise<void> => {
    while (!isCancelled() && cursor < targets.length) {
      const target = targets[cursor++];
      const res = await probeSingleService(target.id, useProxy, mixedPort);
      if (!isCancelled()) {
        onProgress(res);
      }
    }
  };
  const workers: Promise<void>[] = [];
  const count = Math.min(CONCURRENCY, targets.length);
  for (let i = 0; i < count; i++) {
    workers.push(worker());
  }
  await Promise.all(workers);
}
