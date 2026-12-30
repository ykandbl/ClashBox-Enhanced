import ActionUtils from '../utils/ActionUtils'
import { ProxyActionType } from '../model/FormCardConstant'

const localStorage = new LocalStorage()

/** 2×2 当前节点卡片：去掉重复状态标签与无意义引导小字，聚焦节点名、延迟与启停。 */
@Entry(localStorage)
@Component
struct CurrentNodeWidget2x2 {
  readonly fullPercent: string = '100%'
  readonly iconPause: Resource = $r('sys.symbol.pause')
  readonly iconPlay: Resource = $r('sys.symbol.play_fill')
  @Watch('updateFormId') @LocalStorageProp('formId') formId: string = ''
  @LocalStorageProp('proxyEnabled') proxyEnabled: boolean = false
  @LocalStorageProp('currentProxyName') currentProxyName: string = '未选择节点'
  @LocalStorageProp('themeColor') themeColor: ResourceColor = '#0A59F7'
  @LocalStorageProp('delay') delay: number = 0
  @LocalStorageProp('loading') loading: boolean = false
  @LocalStorageProp('tips') tips: string = ''

  updateFormId(): void {
    ActionUtils.updateCardIdAction(this, this.formId)
  }

  private cleanNodeName(): string {
    const clean = `${this.currentProxyName ?? ''}`.replace(/\uD83C\uDDF9\uD83C\uDDFC/g, '').trim()
    if (!clean || clean === '节点名') return '未选择节点'
    return clean
  }

  private delayLabel(): string {
    if (!this.proxyEnabled) return ''
    if (this.delay > 0) return `${this.delay} ms`
    if (this.delay < 0) return '超时'
    return ''
  }

  private delayColor(): ResourceColor {
    if (this.delay > 0 && this.delay <= 500) return '#20A464'
    if (this.delay > 500 && this.delay <= 1000) return '#D99100'
    if (this.delay > 1000 || this.delay < 0) return '#E84040'
    return $r('sys.color.font_secondary')
  }

  build() {
    Column() {
      // 顶部：极简状态点 + 状态文案（单处状态，不再重复）
      Row({ space: 6 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.proxyEnabled ? '#20A464' : $r('sys.color.icon_tertiary'))
        Text(this.loading ? '切换中' : (this.proxyEnabled ? '已连接' : '已停止'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.proxyEnabled ? '#20A464' : $r('sys.color.font_secondary'))
      }
      .width(this.fullPercent)
      .alignItems(VerticalAlign.Center)

      // 中部：绝对视觉主角——节点名称
      Text(this.cleanNodeName())
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .lineHeight(23)
        .fontColor($r('sys.color.font_primary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(this.fullPercent)
        .margin({ top: 10 })

      if (this.tips) {
        Text(this.tips)
          .fontSize(11)
          .fontColor('#E84040')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
      }

      Blank()

      // 底部：左侧实时延迟数字（仅运行时显示）+ 右侧纯净开关按钮
      Row() {
        if (this.delayLabel().length > 0) {
          Text(this.delayLabel())
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.delayColor())
            .maxLines(1)
        }
        Blank()
        Button({ type: ButtonType.Circle }) {
          if (this.loading) {
            LoadingProgress()
              .width(20)
              .height(20)
              .color(Color.White)
          } else {
            SymbolGlyph(this.proxyEnabled ? this.iconPause : this.iconPlay)
              .fontColor([Color.White])
              .fontSize(18)
              .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), true)
          }
        }
        .width(38)
        .height(38)
        .backgroundColor(this.proxyEnabled ? '#20A464' : this.themeColor)
        .onClick(() => {
          this.switchProxy()
        })
      }
      .width(this.fullPercent)
      .alignItems(VerticalAlign.Center)
    }
    .padding(16)
    .width(this.fullPercent)
    .height(this.fullPercent)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor($r('sys.color.comp_background_primary'))
    .onClick(() => {
      ActionUtils.jumpApp(this)
    })
  }

  private switchProxy(): void {
    ActionUtils.SwitchProxyAction(
      this,
      this.proxyEnabled ? ProxyActionType.STOP : ProxyActionType.START,
      this.formId
    )
    this.loading = true
  }
}
