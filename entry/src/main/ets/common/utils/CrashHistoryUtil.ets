import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import fs from '@ohos.file.fs';

const TAG = 'CrashHistoryUtil';
const DOMAIN = 0xA003;
const CRASH_HISTORY_FILE = 'crash_history.json';
const MAX_CRASH_RECORDS = 10;

export interface CrashRecordSummary {
  timestamp: string
  eventName: string
  crashType: string
  exceptionName: string
  exceptionMessage: string
  stackPreview: string
}

function redactCrashText(raw: string): string {
  return raw
    .replace(/https?:\/\/[^\s)]+/gi, '[redacted-url]')
    .replace(/(authorization|token|password|secret|cookie)\s*[:=]\s*[^,;\s]+/gi, '$1=[redacted]')
    .replace(/[A-Za-z0-9+/=_-]{64,}/g, '[redacted-value]')
}

function safeParamString(params: Record<string, Object>, key: string): string {
  try {
    const val = params[key];
    if (val === undefined || val === null) return '';
    return typeof val === 'string' ? val : JSON.stringify(val);
  } catch (_) {
    return '';
  }
}

/**
 * 持久化最近 10 条系统捕获的崩溃/卡死事件摘要（已脱敏），
 * 供「运行与诊断 → 导出诊断包」自动附带，方便不同机型用户提 Issue 时一键附上完整上下文。
 */
export class CrashHistoryUtil {
  private filesDir: string = '';

  init(filesDir: string): void {
    this.filesDir = filesDir;
  }

  private historyPath(): string {
    return this.filesDir ? `${this.filesDir}/${CRASH_HISTORY_FILE}` : '';
  }

  recordEventGroups(groups: Array<hiAppEvent.AppEventGroup>): void {
    if (!this.filesDir || !Array.isArray(groups) || groups.length === 0) return;
    try {
      const existing = this.loadRecords();
      const added: CrashRecordSummary[] = [];
      for (const group of groups) {
        const infos = group?.appEventInfos ?? [];
        for (const info of infos) {
          const params = (info?.params ?? {}) as Record<string, Object>;
          const tsVal = Number(params['time'] ?? Date.now());
          const iso = Number.isFinite(tsVal) && tsVal > 0 ? new Date(tsVal).toISOString() : new Date().toISOString();
          const crashType = safeParamString(params, 'crash_type') || group.name || info.name || 'UNKNOWN';
          let excName = '';
          let excMsg = '';
          let stack = '';
          try {
            const excObj = params['exception'] as Record<string, Object> | undefined;
            if (excObj && typeof excObj === 'object') {
              excName = safeParamString(excObj, 'name');
              excMsg = redactCrashText(safeParamString(excObj, 'message')).slice(0, 240);
              stack = redactCrashText(safeParamString(excObj, 'stack')).slice(0, 800);
            }
          } catch (_) {}
          if (!stack) {
            const threads = safeParamString(params, 'threads');
            if (threads) stack = redactCrashText(threads).slice(0, 800);
          }
          added.push({
            timestamp: iso,
            eventName: info.name || group.name || 'APP_CRASH',
            crashType: crashType,
            exceptionName: excName,
            exceptionMessage: excMsg,
            stackPreview: stack
          });
        }
      }
      if (added.length === 0) return;
      const merged = [...added, ...existing].slice(0, MAX_CRASH_RECORDS);
      const path = this.historyPath();
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(merged, null, 2));
        fs.fsyncSync(file.fd);
      } finally {
        fs.closeSync(file.fd);
      }
      hilog.info(DOMAIN, TAG, `已持久化 ${added.length} 条崩溃/卡死诊断记录`);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, `持久化崩溃记录失败: ${JSON.stringify(err)}`);
    }
  }

  loadRecords(): CrashRecordSummary[] {
    const path = this.historyPath();
    if (!path) return [];
    try {
      if (!fs.accessSync(path)) return [];
      const parsed = JSON.parse(fs.readTextSync(path)) as CrashRecordSummary[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_) {
      return [];
    }
  }

  clearRecords(): void {
    const path = this.historyPath();
    if (!path) return;
    try {
      if (fs.accessSync(path)) fs.unlinkSync(path);
    } catch (_) {}
  }
}

export default new CrashHistoryUtil();
