import { uiMaterial } from '@kit.ArkUI'
import { hilog } from '@kit.PerformanceAnalysisKit'

/**
 * 仅在 API 26+ (HarmonyOS 7) 环境下通过动态 import 加载，避免低版本系统
 * (HarmonyOS 5/6, API 17-25) 在应用启动时解析不存在的 @ohos.arkui.uiMaterial 导致闪退。
 */
export function probeApi26ImmersiveSupport(apiVersion: number): boolean {
  try {
    const supported = uiMaterial.isImmersiveMaterialSupported() === true
    let stateStr = 'unknown'
    let levelStr = 'unknown'
    try {
      const info = uiMaterial.getMaterialInfo()
      stateStr = `${info.state}/${info.type}`
      levelStr = `${uiMaterial.getGlobalMaterialLevel()}`
    } catch (_) {
    }
    hilog.info(0xA002, 'ImmersiveMaterial',
      `api=%{public}d supported=%{public}s info=%{public}s level=%{public}s`,
      apiVersion, `${supported}`, stateStr, levelStr)
    return supported
  } catch (err) {
    hilog.warn(0xA002, 'ImmersiveMaterial', `probe failed: %{public}s`, `${err}`)
    return false
  }
}

export function buildApi26FloatingTabBarMaterial(): uiMaterial.ImmersiveMaterial {
  return new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.REGULAR,
    applyShadow: true,
    interactive: true
  })
}
