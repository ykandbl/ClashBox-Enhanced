import { ClashConfig, getHome, Profile } from "proxy_core";
import { picker, fileUri } from "@kit.CoreFileKit";
import { zlib } from "@kit.BasicServicesKit";
import fs from "@ohos.file.fs";
import { hilog } from "@kit.PerformanceAnalysisKit";
import { Xb_FileUtils, Xb_GetResourceString, Xb_PreferenceUtil, Xb_ToastUtil } from "xb_components";
import { AppConfig, AppState, UIConfig } from "../../entryability/AppState";
import ClashViewModel from "../../entryability/ClashViewModel";
import { cardManager } from "./CardManageUtil";
import { filterStringsByBooleans } from "../entity/Constants";
import { getJsonArrayType } from "../entity/utils";
import { RuleTemplate, RuleTemplateService } from "./RuleTemplateService";

const TAG = 'BackupRestoreUtil';
const DOMAIN = 0xA003;

export interface BackupConfig {
  appConfig: AppConfig
  uiConfig: UIConfig
  configSort: string
  clashConfig: ClashConfig
  configList: Profile[]
  ruleTemplates?: RuleTemplate[]
  jsOverrideEnabled?: boolean
  jsOverrideScript?: string
}

interface ZipBackupManifest {
  schema: string
  exportedAt: string
  appVersion: string
  profileCount: number
  yamlFileCount: number
}

function removeDirRecursive(dirPath: string): void {
  try {
    if (!fs.accessSync(dirPath)) return
    const entries = fs.listFileSync(dirPath)
    for (const entry of entries) {
      const full = `${dirPath}/${entry}`
      try {
        const stat = fs.statSync(full)
        if (stat.isDirectory()) {
          removeDirRecursive(full)
        } else {
          fs.unlinkSync(full)
        }
      } catch (_) {}
    }
    fs.rmdirSync(dirPath)
  } catch (_) {}
}

function copyFileToPath(srcPath: string, dstPath: string): void {
  const srcFile = fs.openSync(srcPath, fs.OpenMode.READ_ONLY)
  const dstFile = fs.openSync(dstPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
  try {
    const buf = new ArrayBuffer(65536)
    let offset = 0
    while (true) {
      const readLen = fs.readSync(srcFile.fd, buf, { offset })
      if (readLen <= 0) break
      fs.writeSync(dstFile.fd, buf, { length: readLen })
      offset += readLen
    }
    fs.fsyncSync(dstFile.fd)
  } finally {
    fs.closeSync(srcFile.fd)
    fs.closeSync(dstFile.fd)
  }
}

class BackupRestoreUtil {
  private static context: Context

  public init(context: Context) {
    BackupRestoreUtil.context = context
  }

  private async collectBackupConfig(): Promise<BackupConfig> {
    const appConfig: AppConfig = AppStorage.get<AppConfig>("appConfig") ?? new AppConfig()
    const uiConfig: UIConfig = AppStorage.get<UIConfig>("uiConfig") ?? new UIConfig()
    const configSort: string = await Xb_PreferenceUtil.get('config_sort', '')
    const clashConfig: ClashConfig = AppStorage.get<ClashConfig>("clashConfig") ?? new ClashConfig()
    const configList = await ClashViewModel.getProfiles()
    let jsOverrideEnabled = false
    let jsOverrideScript = ''
    try {
      const jsState = await ClashViewModel.getJsOverride()
      jsOverrideEnabled = jsState.enabled === true
      jsOverrideScript = jsState.script ?? ''
    } catch (_) {}

    return {
      appConfig: appConfig,
      uiConfig: uiConfig,
      configSort: configSort,
      clashConfig: clashConfig,
      configList: configList,
      ruleTemplates: RuleTemplateService.list(),
      jsOverrideEnabled: jsOverrideEnabled,
      jsOverrideScript: jsOverrideScript
    }
  }

  /**
   * 打包完整本地 ZIP 备份：包含设置、偏好、规则模板、JS 覆写脚本以及每份订阅的本地 YAML 文件。
   */
  public async exportLocalZip(hostContext: Context): Promise<boolean> {
    const ctx = hostContext || BackupRestoreUtil.context
    const stamp = Date.now()
    const stageDir = `${ctx.cacheDir}/backup_stage_${stamp}`
    const tempZipPath = `${ctx.cacheDir}/ClashBox-Backup-${stamp}.zip`
    try {
      const backupConfig = await this.collectBackupConfig()
      fs.mkdirSync(stageDir, true)
      const profilesStageDir = `${stageDir}/profiles`
      fs.mkdirSync(profilesStageDir, true)

      const homeDir = await getHome(ctx)
      let yamlFileCount = 0
      for (const profile of backupConfig.configList) {
        if (!profile.id) continue
        const srcYaml = `${homeDir}/profiles/${profile.id}/config.yaml`
        try {
          if (fs.accessSync(srcYaml)) {
            const dstProfileDir = `${profilesStageDir}/${profile.id}`
            fs.mkdirSync(dstProfileDir, true)
            copyFileToPath(srcYaml, `${dstProfileDir}/config.yaml`)
            yamlFileCount++
          }
        } catch (_) {}
      }

      const manifest: ZipBackupManifest = {
        schema: 'clashbox-backup-zip/v1',
        exportedAt: new Date().toISOString(),
        appVersion: AppState.versionName,
        profileCount: backupConfig.configList.length,
        yamlFileCount: yamlFileCount
      }
      const writeText = (p: string, text: string): void => {
        const f = fs.openSync(p, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
        try {
          fs.writeSync(f.fd, text)
          fs.fsyncSync(f.fd)
        } finally {
          fs.closeSync(f.fd)
        }
      }
      writeText(`${stageDir}/manifest.json`, JSON.stringify(manifest, null, 2))
      writeText(`${stageDir}/settings.json`, JSON.stringify(backupConfig, null, 2))

      await zlib.compressFile(stageDir, tempZipPath, {
        level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION,
        memLevel: zlib.MemLevel.MEM_LEVEL_DEFAULT,
        strategy: zlib.CompressStrategy.COMPRESS_STRATEGY_DEFAULT_STRATEGY
      })

      const fileName = `ClashBox-Backup-${AppState.versionName || 'local'}-${stamp}.zip`
      const docPicker = new picker.DocumentViewPicker(ctx)
      const saveOpts = new picker.DocumentSaveOptions()
      saveOpts.newFileNames = [fileName]
      saveOpts.fileSuffixChoices = ['ZIP 备份|.zip']
      const uris = await docPicker.save(saveOpts)
      if (!uris || uris.length === 0 || !uris[0]) {
        return false
      }
      const dstFile = fs.openSync(uris[0], fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
      const srcFile = fs.openSync(tempZipPath, fs.OpenMode.READ_ONLY)
      try {
        const buf = new ArrayBuffer(65536)
        let offset = 0
        while (true) {
          const readLen = fs.readSync(srcFile.fd, buf, { offset })
          if (readLen <= 0) break
          fs.writeSync(dstFile.fd, buf, { length: readLen })
          offset += readLen
        }
        fs.fsyncSync(dstFile.fd)
      } finally {
        fs.closeSync(srcFile.fd)
        fs.closeSync(dstFile.fd)
      }
      Xb_ToastUtil.showToast({
        message: `本地 ZIP 备份已导出（含 ${backupConfig.configList.length} 份配置）`,
        duration: 2400
      })
      return true
    } catch (err) {
      hilog.error(DOMAIN, TAG, `导出本地 ZIP 备份失败: ${JSON.stringify(err)}`)
      Xb_ToastUtil.showToast({ message: `ZIP 备份导出失败：${(err as Error)?.message ?? ''}`, duration: 2400 })
      return false
    } finally {
      removeDirRecursive(stageDir)
      try {
        if (fs.accessSync(tempZipPath)) fs.unlinkSync(tempZipPath)
      } catch (_) {}
    }
  }

  /**
   * 从本地 ZIP 备份恢复全部配置、本地 YAML、规则模板与 JS 覆写脚本。
   */
  public async importLocalZip(hostContext: Context): Promise<boolean> {
    const ctx = hostContext || BackupRestoreUtil.context
    const stamp = Date.now()
    const tempZipPath = `${ctx.cacheDir}/restore_${stamp}.zip`
    const extractDir = `${ctx.cacheDir}/restore_out_${stamp}`
    try {
      const docPicker = new picker.DocumentViewPicker(ctx)
      const selectOpts = new picker.DocumentSelectOptions()
      selectOpts.maxSelectNumber = 1
      selectOpts.fileSuffixFilters = ['ZIP 备份|.zip']
      const uris = await docPicker.select(selectOpts)
      if (!uris || uris.length === 0 || !uris[0]) {
        return false
      }

      // 将用户选择的 URI 复制到应用 cache 后解压
      const srcFile = fs.openSync(uris[0], fs.OpenMode.READ_ONLY)
      const dstFile = fs.openSync(tempZipPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC)
      try {
        const buf = new ArrayBuffer(65536)
        let offset = 0
        while (true) {
          const readLen = fs.readSync(srcFile.fd, buf, { offset })
          if (readLen <= 0) break
          fs.writeSync(dstFile.fd, buf, { length: readLen })
          offset += readLen
        }
        fs.fsyncSync(dstFile.fd)
      } finally {
        fs.closeSync(srcFile.fd)
        fs.closeSync(dstFile.fd)
      }

      fs.mkdirSync(extractDir, true)
      await zlib.decompressFile(tempZipPath, extractDir, {})

      // 兼容直接打包目录或根目录平铺两种结构
      let rootDir = extractDir
      if (!fs.accessSync(`${rootDir}/settings.json`)) {
        const subEntries = fs.listFileSync(extractDir)
        for (const entry of subEntries) {
          const candidate = `${extractDir}/${entry}`
          if (fs.accessSync(`${candidate}/settings.json`)) {
            rootDir = candidate
            break
          }
        }
      }

      const settingsPath = `${rootDir}/settings.json`
      if (!fs.accessSync(settingsPath)) {
        Xb_ToastUtil.showToast({ message: '无效的 ClashBox ZIP 备份文件（缺少 settings.json）', duration: 2400 })
        return false
      }

      const parsed = JSON.parse(fs.readTextSync(settingsPath)) as BackupConfig
      const homeDir = await getHome(ctx)
      const profilesExtractDir = `${rootDir}/profiles`
      try {
        if (fs.accessSync(profilesExtractDir)) {
          const profileIds = fs.listFileSync(profilesExtractDir)
          for (const pid of profileIds) {
            const srcYaml = `${profilesExtractDir}/${pid}/config.yaml`
            if (fs.accessSync(srcYaml)) {
              const dstDir = `${homeDir}/profiles/${pid}`
              fs.mkdirSync(dstDir, true)
              copyFileToPath(srcYaml, `${dstDir}/config.yaml`)
            }
          }
        }
      } catch (copyErr) {
        hilog.warn(DOMAIN, TAG, `恢复部分本地 YAML 失败: ${JSON.stringify(copyErr)}`)
      }

      await this.applyRestoredConfig(parsed)
      return true
    } catch (err) {
      hilog.error(DOMAIN, TAG, `从本地 ZIP 恢复失败: ${JSON.stringify(err)}`)
      Xb_ToastUtil.showToast({ message: `ZIP 恢复失败：${(err as Error)?.message ?? ''}`, duration: 2400 })
      return false
    } finally {
      removeDirRecursive(extractDir)
      try {
        if (fs.accessSync(tempZipPath)) fs.unlinkSync(tempZipPath)
      } catch (_) {}
    }
  }

  private async applyRestoredConfig(config: BackupConfig): Promise<void> {
    if (config.appConfig) {
      AppStorage.set("appConfig", config.appConfig)
      try {
        cardManager.setAppConfig(config.appConfig)
      } catch (_) {}
    }
    if (config.uiConfig) {
      const type = getJsonArrayType(config.uiConfig.isShowHomeCard)
      if (type === 'boolean') {
        config.uiConfig.isShowHomeCard = filterStringsByBooleans(config.uiConfig.isShowHomeCard, 'string') as string
      }
      AppStorage.set("uiConfig", config.uiConfig)
    }
    if (config.clashConfig) {
      AppStorage.set("clashConfig", config.clashConfig)
      try {
        cardManager.setClashConfig(config.clashConfig)
      } catch (_) {}
    }
    if (Array.isArray(config.ruleTemplates) && config.ruleTemplates.length > 0) {
      for (const tpl of config.ruleTemplates) {
        try {
          RuleTemplateService.save(tpl)
        } catch (_) {}
      }
    }
    if (typeof config.jsOverrideScript === 'string') {
      try {
        await ClashViewModel.setJsOverride(config.jsOverrideEnabled === true, config.jsOverrideScript)
      } catch (_) {}
    }
    if (Array.isArray(config.configList)) {
      try {
        await ClashViewModel.addOrUpdateProfiles(config.configList)
      } catch (err) {
        hilog.warn(DOMAIN, TAG, `恢复配置列表异常: ${JSON.stringify(err)}`)
      }
    }
    try {
      await Xb_PreferenceUtil.put('config_sort', config.configSort ?? '')
      await Xb_PreferenceUtil.save()
    } catch (_) {}
    Xb_ToastUtil.showToast({ message: $r('app.string.import_success') })
    setTimeout(() => {
      Xb_ToastUtil.restartApp()
    }, 1800)
  }

  public async backup(): Promise<string> {
    try {
      const backupConfig = await this.collectBackupConfig()
      const file_path = await Xb_FileUtils.exportDataByFile<BackupConfig>('ClashBoxConfig', backupConfig, BackupRestoreUtil.context, false)
      console.log(`ClashBoxConfig.backup 配置文件导出成功 备份文件的缓存路径为：${file_path}`)
      return file_path
    } catch (err) {
      Xb_ToastUtil.showToast({ message: $r('app.string.export_failed') })
      console.error(`ClashBoxConfig.backup 配置文件导出失败 code: ${err.code} message: ${err.message}`)
      return ''
    }
  }

  public async restore(config: BackupConfig | null = null) {
    if (config === null) {
      Xb_FileUtils.openFile(BackupRestoreUtil.context).then(async (uri) => {
        if (uri) {
          const imported = await Xb_FileUtils.importDataByFile<BackupConfig>(uri)
          if (imported) {
            await this.applyRestoredConfig(imported)
          } else {
            console.error(`ClashBoxConfig.restore 配置解析失败`)
            Xb_ToastUtil.showToast({ message: Xb_GetResourceString($r('app.string.import_failed'), this) + '配置解析失败' })
          }
        } else {
          Xb_ToastUtil.showToast({ message: Xb_GetResourceString($r('app.string.import_failed'), BackupRestoreUtil.context) + '文件uri不存在' })
          console.error(`ClashBoxConfig.restore 文件uri不存在`)
        }
      })
    } else {
      await this.applyRestoredConfig(config)
    }
  }
}

export default new BackupRestoreUtil()
