import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

interface PersistedProxyNode {
  p?: string
}

interface PersistedIpInfo {
  ip: string
  country: string
}

function sanitizeNodeName(rawName: string): string {
  return `${rawName ?? ''}`
    .replace(/\uD83C\uDDF9\uD83C\uDDFC/g, '')
    .replace(/^\s+/, '')
    .trim()
}

export default class EntryFormAbility extends FormExtensionAbility {
  private persistFormId(formId: string): void {
    if (!formId) return
    try {
      const store = preferences.getPreferencesSync(this.context, { name: 'cardPreference' })
      const list = store.getSync('formId', []) as string[]
      if (!list.includes(formId)) {
        list.push(formId)
        store.putSync('formId', list)
        store.flushSync()
      }
    } catch (_) {
    }
  }

  /** @description 卡片添加生命周期 */
  onAddForm(want: Want) {
    const formId = want.parameters ? (want.parameters[formInfo.FormParam.IDENTITY_KEY] as string ?? '') : ''
    let proxyEnabled = false
    let currentProxyName = '未选择节点'
    let delay = 0
    let remoteIp: PersistedIpInfo = { ip: '未查询', country: '' }
    try {
      const store = preferences.getPreferencesSync(this.context, { name: 'cardPreference' })
      proxyEnabled = store.getSync('vpnDesiredRunning', false) as boolean
      const selected = store.getSync('selectedProxyNode', null) as PersistedProxyNode | null
      if (selected && selected.p) {
        currentProxyName = sanitizeNodeName(selected.p) || selected.p
      }
      delay = store.getSync('lastDelay', 0) as number
      const rawIp = store.getSync('lastRemoteIp', '') as string
      if (rawIp) {
        const parsed = JSON.parse(rawIp) as PersistedIpInfo
        if (parsed && parsed.ip) {
          remoteIp = { ip: parsed.ip, country: parsed.country ?? '' }
        }
      }
    } catch (_) {
    }
    this.persistFormId(formId)
    return formBindingData.createFormBindingData({
      'formId': formId,
      'proxyEnabled': proxyEnabled,
      'currentProxyName': currentProxyName,
      'remoteIp': remoteIp as Object,
      'delay': delay,
      'loading': false,
      'tips': ''
    })
  }

  onCastToNormalForm(formId: string) {
    this.persistFormId(formId)
  }

  onUpdateForm(formId: string) {
    // Called to notify the form provider to update a specified form.
  }

  onFormEvent(formId: string, message: string) {
    // Called when a specified message event defined by the form provider is triggered.
  }

  /** @description 卡片删除生命周期 */
  onRemoveForm(formId: string) {
    // Called to notify the form provider that a specified form has been destroyed.
    const store = preferences.getPreferencesSync(this.context, { name: 'cardPreference' })
    let list = store.getSync('formId', []) as string[]
    // 移除卡片ID
    list = list.filter(id => id !== formId)
    // 持久化存储
    store.putSync('formId', list)
    store.flushSync()
  }

  onAcquireFormState(want: Want) {
    // Called to return a {@link FormState} object.
    return formInfo.FormState.READY;
  }
}