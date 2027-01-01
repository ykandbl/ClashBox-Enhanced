import type { uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { hilog } from '@kit.PerformanceAnalysisKit'

interface ImmersiveApi26Module {
  probeApi26ImmersiveSupport: (apiVersion: number) => boolean
  buildApi26FloatingTabBarMaterial: () => uiMaterial.ImmersiveMaterial
}

let cachedImmersiveSupport: boolean | undefined = undefined
let loadedApi26Module: ImmersiveApi26Module | undefined = undefined
let preloadPromise: Promise<boolean> | undefined = undefined

/**
 * 仅在 API 26+ (HarmonyOS 7) 上动态加载沉浸光感模块。
 * 在 HarmonyOS 5/6 (API 17-25) 上完全不加载 @ohos.arkui.uiMaterial，
 * 彻底杜绝低版本系统模块解析失败导致的启动闪退。
 */
export async function preloadImmersiveMaterial(): Promise<boolean> {
  if (cachedImmersiveSupport !== undefined) {
    return cachedImmersiveSupport
  }
  const apiVersion = deviceInfo.sdkApiVersion
  if (apiVersion < 26) {
    cachedImmersiveSupport = false
    AppStorage.setOrCreate('immersiveMaterialReady', false)
    AppStorage.set('immersiveMaterialReady', false)
    return false
  }
  if (!preloadPromise) {
    preloadPromise = import('./ImmersiveMaterialApi26').then((mod: ImmersiveApi26Module): boolean => {
      loadedApi26Module = mod
      const supported = mod.probeApi26ImmersiveSupport(apiVersion)
      cachedImmersiveSupport = supported
      AppStorage.setOrCreate('immersiveMaterialReady', supported)
      AppStorage.set('immersiveMaterialReady', supported)
      hilog.info(0xFF00, 'ImmersiveMaterial', `preload done api=%{public}d supported=%{public}s`, apiVersion, `${supported}`)
      return supported
    }).catch((err: Error): boolean => {
      hilog.error(0xFF00, 'ImmersiveMaterial', `dynamic load failed: %{public}s`, err?.message ?? `${err}`)
      cachedImmersiveSupport = false
      AppStorage.setOrCreate('immersiveMaterialReady', false)
      AppStorage.set('immersiveMaterialReady', false)
      return false
    })
  }
  return await preloadPromise
}

/**
 * 判断当前设备是否支持鸿蒙 7（API 26+）系统级“沉浸光感”材质能力。
 * 低版本系统（API 17–25）或模块尚未就绪时返回 false，自动走旧版悬浮栏/毛玻璃回退。
 */
export function supportsImmersiveMaterial(): boolean {
  if (cachedImmersiveSupport !== undefined) {
    return cachedImmersiveSupport
  }
  const apiVersion = deviceInfo.sdkApiVersion
  if (apiVersion < 26) {
    cachedImmersiveSupport = false
    return false
  }
  // 触发后台预加载（正常情况下已在 EntryAbility.onCreate 完成）
  void preloadImmersiveMaterial()
  return false
}

export function isImmersiveMaterialActive(blurEnabled: boolean): boolean {
  return blurEnabled && supportsImmersiveMaterial() && loadedApi26Module !== undefined
}

/**
 * 构建鸿蒙 7 原生 `Tabs.barFloatingStyle` 使用的沉浸光感系统材质。
 * 仅在 `isImmersiveMaterialActive(...) === true` 时调用，确保低版本设备不触发 API 26 接口。
 */
export function createFloatingTabBarMaterial(): uiMaterial.ImmersiveMaterial | undefined {
  if (!loadedApi26Module) return undefined
  try {
    return loadedApi26Module.buildApi26FloatingTabBarMaterial()
  } catch (err) {
    hilog.warn(0xA002, 'ImmersiveMaterial', `create material failed: %{public}s`, `${err}`)
    return undefined
  }
}
