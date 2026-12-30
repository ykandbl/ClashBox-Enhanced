import { IpInfo } from 'proxy_core'
import ActionUtils from '../utils/ActionUtils'
import { ProxyActionType } from '../model/FormCardConstant'

const localStorage = new LocalStorage()

/** 2×4 横向总览卡片：仿鸿蒙系统双栏信息排布——左侧节点与启停，右侧延迟/出口/时长一目了然。 */
@Entry(localStorage)
@Component
struct ProxyDashboardWidget2x4 {
  readonly fullPercent: string = '100%'
  readonly iconPause: Resource = $r('sys.symbol.pause')
  readonly iconPlay: Resource = $r('sys.symbol.play_fill')
  @Watch('updateFormId') @LocalStorageProp('formId') formId: string = ''
  @LocalStorageProp('proxyEnabled') proxyEnabled: boolean = false
  @LocalStorageProp('proxyStartingDuration') proxyStartingDuration: string = '00:00:00'
  @LocalStorageProp('currentProxyName') currentProxyName: string = '未选择节点'
  @LocalStorageProp('remoteIp') remoteIp: IpInfo = {
    ip: '',
    country: ''
  }
  @LocalStorageProp('delay') delay: number = 0
  @LocalStorageProp('themeColor') themeColor: ResourceColor = '#0A59F7'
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

  private delayValue(): string {
    if (!this.proxyEnabled) return '—'
    if (this.delay > 0) return `${this.delay} ms`
    if (this.delay < 0) return '超时'
    return '—'
  }

  private delayColor(): ResourceColor {
    if (!this.proxyEnabled) return $r('sys.color.font_secondary')
    if (this.delay > 0 && this.delay <= 500) return '#20A464'
    if (this.delay > 500 && this.delay <= 1000) return '#D99100'
    if (this.delay > 1000 || this.delay < 0) return '#E84040'
    return $r('sys.color.font_primary')
  }

  private ipValue(): string {
    const ip = `${this.remoteIp?.ip ?? ''}`.trim()
    if (!ip || ip === 'Unknown' || ip === '未查询') return '—'
    return ip
  }

  private durationValue(): string {
    if (!this.proxyEnabled) return '—'
    return this.proxyStartingDuration || '00:00:00'
  }

  build() {
    Row({ space: 14 }) {
      // 左栏：状态 + 节点名称 + 开关胶囊
      Column() {
        Row({ space: 6 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.proxyEnabled ? '#20A464' : $r('sys.color.icon_tertiary'))
          Text(this.loading ? '切换中' : (this.proxyEnabled ? '运行中' : '已停止'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.proxyEnabled ? '#20A464' : $r('sys.color.font_secondary'))
        }
        .alignItems(VerticalAlign.Center)

        Text(this.cleanNodeName())
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .lineHeight(21)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width(this.fullPercent)
          .margin({ top: 8 })

        if (this.tips) {
          Text(this.tips)
            .fontSize(11)
            .fontColor('#E84040')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }

        Blank()

        Button({ type: ButtonType.Capsule }) {
          Row({ space: 6 }) {
            if (this.loading) {
              LoadingProgress()
                .width(15)
                .height(15)
                .color(this.proxyEnabled ? '#E84040' : Color.White)
            } else {
              SymbolGlyph(this.proxyEnabled ? this.iconPause : this.iconPlay)
                .fontColor([this.proxyEnabled ? '#E84040' : Color.White])
                .fontSize(14)
            }
            Text(this.proxyEnabled ? '停止' : '启动')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.proxyEnabled ? '#E84040' : Color.White)
          }
          .alignItems(VerticalAlign.Center)
        }
        .height(34)
        .width(96)
        .backgroundColor(this.proxyEnabled ? '#1AE84040' : this.themeColor)
        .onClick(() => {
          this.switchProxy()
        })
      }
      .layoutWeight(1)
      .height(this.fullPercent)
      .alignItems(HorizontalAlign.Start)

      // 竖向极细分割线
      Row()
        .width(0.5)
        .height('86%')
        .backgroundColor($r('sys.color.comp_divider'))

      // 右栏：3 行核心指标（延迟 / 出口 IP / 时长）
      Column() {
        Row() {
          Text('延迟')
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
          Blank()
          Text(this.delayValue())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.delayColor())
            .maxLines(1)
        }
        .width(this.fullPercent)
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        Row()
          .width(this.fullPercent)
          .height(0.5)
          .backgroundColor($r('sys.color.comp_divider'))

        Row() {
          Text('出口')
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
          Blank()
          Text(this.ipValue())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 108 })
        }
        .width(this.fullPercent)
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        Row()
          .width(this.fullPercent)
          .height(0.5)
          .backgroundColor($r('sys.color.comp_divider'))

        Row() {
          Text('时长')
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
          Blank()
          Text(this.durationValue())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
        }
        .width(this.fullPercent)
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height(this.fullPercent)
    }
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .width(this.fullPercent)
    .height(this.fullPercent)
    .alignItems(VerticalAlign.Center)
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
