import { uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { hilog } from '@kit.PerformanceAnalysisKit'

let cachedImmersiveSupport: boolean | undefined = undefined
let loggedDiagnostics: boolean = false

/**
 * 判断当前设备是否支持鸿蒙 7（API 26+）系统级“沉浸光感”材质能力。
 * 低版本系统（API 17–25）或不支持沉浸材质的硬件自动返回 false，走旧版悬浮栏/毛玻璃回退。
 */
export function supportsImmersiveMaterial(): boolean {
  if (cachedImmersiveSupport !== undefined) {
    return cachedImmersiveSupport
  }
  try {
    const apiVersion = deviceInfo.sdkApiVersion
    if (apiVersion < 26) {
      cachedImmersiveSupport = false
      return false
    }
    const supported = uiMaterial.isImmersiveMaterialSupported() === true
    let stateStr = 'unknown'
    let levelStr = 'unknown'
    try {
      const info = uiMaterial.getMaterialInfo()
      stateStr = `${info.state}/${info.type}`
      levelStr = `${uiMaterial.getGlobalMaterialLevel()}`
    } catch (_) {
    }
    cachedImmersiveSupport = supported
    if (!loggedDiagnostics) {
      loggedDiagnostics = true
      hilog.info(0xA002, 'ImmersiveMaterial',
        `api=%{public}d supported=%{public}s info=%{public}s level=%{public}s`,
        apiVersion, `${supported}`, stateStr, levelStr)
    }
    return cachedImmersiveSupport
  } catch (err) {
    hilog.warn(0xA002, 'ImmersiveMaterial', `probe failed: %{public}s`, `${err}`)
  }
  cachedImmersiveSupport = false
  return false
}

export function isImmersiveMaterialActive(blurEnabled: boolean): boolean {
  return blurEnabled && supportsImmersiveMaterial()
}

/**
 * 构建鸿蒙 7 原生 `Tabs.barFloatingStyle` 使用的沉浸光感系统材质。
 * 仅在 `isImmersiveMaterialActive(...) === true` 时调用，确保低版本设备不触发 API 26 接口。
 */
export function createFloatingTabBarMaterial(): uiMaterial.ImmersiveMaterial {
  return new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.REGULAR,
    applyShadow: true,
    interactive: true
  })
}
