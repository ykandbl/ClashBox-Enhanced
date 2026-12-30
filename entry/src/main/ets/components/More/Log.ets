import { SymbolGlyphModifier } from "@kit.ArkUI"
import { MoreTop } from "./MoreTopBuilder"
import { Nothing, skipRowList, icon_primary } from "../Common/Common"
import { timestampToDateTime } from "../../common/utils/TimeConvertUtil"
import { ClashConfig, LogLevel } from "proxy_core"
import { AppConfig, UIConfig } from "../../entryability/AppState"
import { EventHub, EventKey } from "../../common/EventHub"
import { BORDER_RADIUS_20, CONTENT_END_OFFSET_150, LogData,
  NullLogData,
  TAB_CONTENT_TITLE_HEIGHT } from "../../common/entity/Constants"
import { customAnimationUtil } from "../../common/utils/Animation"
import { hilog } from "@kit.PerformanceAnalysisKit"
import { universalSearch } from "../../common/utils/SmartSearchUtil"
import { NeedClearMoreStack, PageMargin } from "../../common/breakpoint/BreakPoint"
import { Xb_Copy } from "xb_components/src/main/ets/utils/ClipBoardUtil"
import { Xb_ToastUtil } from "xb_components"

interface LogFilterChip {
  key: string
  label: string
}

const LOG_FILTER_CHIPS: LogFilterChip[] = [
  { key: 'all', label: '全部' },
  { key: 'info', label: 'Info' },
  { key: 'warning', label: 'Warn' },
  { key: 'error', label: 'Error' }
]

@Builder
export function LogBuilder(name: string, param: Object){
  Log()
}

@Component
struct Log {

  // 更多页面栈
  private morePageInfos: NavPathStack = AppStorage.get<NavPathStack>('MoreNavPathStack') as NavPathStack
  private pageInfos: NavPathStack = AppStorage.get<NavPathStack>('NavPathStack') as NavPathStack
  @StorageLink('clashConfig') clashConfig: ClashConfig = new ClashConfig()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()

  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @Consume searchText: string
  // 页面本地级别筛选：'all' | 'info' | 'warning' | 'error'，不污染内核 clashConfig['log-level']
  @State selectedLogFilter: string = 'all'
  // 数据（数据本体在Index，本页只读不覆写）
  @Consume logListData: Array<LogData>

  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageProp('topRectHeight') topRectHeight: number = 0
  @State filterChecked: number = 0

  @Consume isSearching: boolean
  // 临时名称正序变量
  @State theSortNameUp: boolean = false
  @State EnableLogger: boolean = false
  // 是否进入二级界面
  @Consume isSecondary: boolean
  @Consume needSearch: boolean
  // page内顶部标题偏移量
  @Consume curYOffset: number

  build() {
    NavDestination() {
      Stack() {
        // 导航区
        MoreTop({
          title: $r('app.string.Log'),
          name: 'Log',
          enableClick2: false,
          icon2: $r('sys.symbol.dot_grid_2x2'),
          theMenu: (): void => { this.MoreMenu() }
        })

        Column() {
          Blank().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 6)
          // 主体
          if (this.appConfig.enableLogger === false) {
            Column() {
              SymbolGlyph($r('sys.symbol.checkmark_circle'))
                .fontSize(24)
                .fontColor([icon_primary])
                .margin({ bottom: 4 })
              Text($r('app.string.EnableLoggerPrompt'))
            }
            .transition(customAnimationUtil.isScaleTranFast(0, this.uiConfig))
            .zIndex(1)
            .alignItems(HorizontalAlign.Center)
            .justifyContent(FlexAlign.Center)
            .width('100%')
            .height('85%')
          } else if (this.logListData.length === 0) {
            Nothing({ name: $r('app.string.Log') })
          } else {
            Row({ space: 6 }) {
              ForEach(LOG_FILTER_CHIPS, (chip: LogFilterChip) => {
                Text(chip.label)
                  .fontSize(12)
                  .fontWeight(this.selectedLogFilter === chip.key ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedLogFilter === chip.key ? Color.White : $r('sys.color.font_secondary'))
                  .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                  .borderRadius(14)
                  .backgroundColor(this.selectedLogFilter === chip.key ?
                    this.icon_emphasize : $r('app.color.container_background'))
                  .onClick(() => {
                    this.selectedLogFilter = chip.key
                  })
              }, (chip: LogFilterChip) => chip.key)
              Blank()
              Text(`${this.visibleLogs().length} 条`)
                .fontSize(12)
                .fontColor($r('sys.color.font_tertiary'))
            }
            .width('100%')
            .padding({
              left: PageMargin(this.widthBp, this.heightBp),
              right: PageMargin(this.widthBp, this.heightBp),
              bottom: 8
            })
            Scroll() {
              List({ space: 10 }) {
                ForEach(this.visibleLogs(), (item: LogData, index: number) => {
                  ListItem() {
                    if (item.logSkip) {
                      // 需要跳转详情
                      skipRowList({
                        title: `${item.logType} ${timestampToDateTime(item.logTime * 1000)}`,
                        subtitle: `${item.LogDetails}`,
                        tips: this.logTipsBuilder
                      }).onClick(() => {
                        // 跳转至详情页
                        if (this.widthBp < 2) {
                          this.pageInfos.pushPathByName('LogDetails', item, true)
                        } else {
                          this.morePageInfos.pushPathByName('LogDetails', item, true)
                        }
                      })
                    } else {
                      // 无跳转：点击直接复制日志内容
                      Row() {
                        Column() {
                          Text(`${item.logType} ${timestampToDateTime(item.logTime * 1000)}`)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(item.logType === LogLevel.Error ? Color.Red :
                              (item.logType === LogLevel.Warning ? '#D97706' : icon_primary))
                            .fontSize(15)
                          Text(`${item.LogDetails}`)
                            .fontWeight(FontWeight.Normal)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .maxLines(2)
                            .margin({ top: 2 })
                            .fontSize(13)
                            .fontColor($r('sys.color.font_secondary'))
                        }.layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .borderRadius(BORDER_RADIUS_20)
                      .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
                      .backgroundColor($r('app.color.container_background'))
                      .padding(12)
                      .onClick(() => {
                        Xb_Copy(`[${item.logType}] ${timestampToDateTime(item.logTime * 1000)} ${item.LogDetails}`)
                        Xb_ToastUtil.showToast({ message: '已复制日志', duration: 1500 })
                      })
                    }
                  }.width('100%')
                  .transition(customAnimationUtil.isScaleTranFast(index, this.uiConfig))
                })

              }
              .width('100%')
              .height('100%')
              .contentEndOffset(CONTENT_END_OFFSET_150)
              .padding({ right: PageMargin(this.widthBp, this.heightBp), left: PageMargin(this.widthBp, this.heightBp) })
              .chainAnimation(true)
              .nestedScroll({
                scrollForward: NestedScrollMode.PARENT_FIRST,
                scrollBackward: NestedScrollMode.SELF_FIRST
              })
            }
            .edgeEffect(this.uiConfig.isAnimation?EdgeEffect.Spring:null)//,{alwaysEnabled:true})
            .onDidScroll((xOffset: number, yOffset: number): void => {
              // 累计计算当前父组件滚动在Y轴方向的偏移量
              if (this.uiConfig.isAnimation){
                this.curYOffset += yOffset
              }
              // console.info("yOffset" + this.curYOffset);
            })
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Start)

        /* if (this.isShowMenu) {
           MoreMenu({
             isShowMenu: this.isShowMenu,
             EnableLogger: this.EnableLogger
           })
             .zIndex(2)
         }*/

      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
    .onShown(() => {
      // 初始化搜索按钮
      this.needSearch = this.appConfig.enableLogger
    })
    .onWillHide(() => {
      this.needSearch = false
      this.isSearching = false
    })
    .onBackPressed(() => {
      if(this.isSearching) {
        this.isSearching = false
        this.searchText = ''
        return true
      }
      if (NeedClearMoreStack(this.widthBp, this.heightBp)) {
        this.pageInfos.clear()
        this.morePageInfos.clear()
        this.isSecondary = false
        return false
      } else {
       // this.isSecondary = false
        return false
      }
    })
  }

  aboutToAppear(): void {
  }

  /** 只读计算视图：按时间排序 + 级别筛选 + 关键词搜索，永不原地修改全局 logListData。 */
  private visibleLogs(): Array<LogData> {
    const desc = this.uiConfig.LogSortTime === 0
    let logs = this.logListData.slice()
    logs.sort((a: LogData, b: LogData): number => desc ? (b.logTime - a.logTime) : (a.logTime - b.logTime))
    if (this.selectedLogFilter === 'info') {
      logs = logs.filter((l: LogData): boolean => l.logType === LogLevel.Info)
    } else if (this.selectedLogFilter === 'warning') {
      logs = logs.filter((l: LogData): boolean => l.logType === LogLevel.Warning)
    } else if (this.selectedLogFilter === 'error') {
      logs = logs.filter((l: LogData): boolean => l.logType === LogLevel.Error)
    }
    const keyword = this.isSearching ? this.searchText.trim().toLowerCase() : ''
    if (keyword.length > 0) {
      const tokens = keyword.split(/\s+/).filter((t: string): boolean => t.length > 0)
      logs = logs.filter((l: LogData): boolean => {
        const hay = `${l.logType} ${l.LogDetails}`.toLowerCase()
        return tokens.every((token: string): boolean => hay.indexOf(token) >= 0)
      })
    }
    return logs
  }

  @Builder
  MoreMenu() {
    Menu() {
      MenuItem({
        content: $r('app.string.EnableLogger'),
        symbolEndIcon: this.appConfig.enableLogger ? new SymbolGlyphModifier($r('sys.symbol.checkmark')) : undefined
      })
        .selected(this.appConfig.enableLogger ?? false)
        .onChange((selected) => {
          this.appConfig.enableLogger = !this.appConfig.enableLogger
          this.needSearch = this.appConfig.enableLogger
          EventHub.sendEvent(EventKey.StartLog, this.appConfig.enableLogger)
        })
      if (this.appConfig.enableLogger) {
        MenuItem({ content: $r('app.string.ClearLogs')})
          .onClick(() => {
            // 清空日志操作
            EventHub.sendEvent(EventKey.ClearLog)
          })
        MenuItem({ content: $r('app.string.ExportLog')})
          .onClick(() => {
            // 导出日志操作
            EventHub.sendEvent(EventKey.ExportLog)
          })
        MenuItem({
          builder: ():void => this.SortMenu(),
          content: $r('app.string.sort'),
          symbolEndIcon: new SymbolGlyphModifier($r('sys.symbol.chevron_right'))
        })
        MenuItem({
          builder: ():void => this.FilterMenu(),
          content: $r('app.string.filter'),
          symbolEndIcon: new SymbolGlyphModifier($r('sys.symbol.chevron_right'))
        })
      }
    }
  }

  @Builder
  SortMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.sort') })
        .contentFont({ weight: FontWeight.Bold })
      MenuItem({
        content: $r('app.string.sort_time'),
        symbolEndIcon: new SymbolGlyphModifier(this.uiConfig.LogSortTime === 0 ? $r('sys.symbol.arrow_up') : $r('sys.symbol.arrow_down'))
      })
        .onClick(() => {
          if (this.uiConfig.LogSortTime === 0) {
            this.uiConfig.LogSortTime = 1
          } else {
            this.uiConfig.LogSortTime = 0
          }
        })
    }
  }

  @Builder
  FilterMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.filter') })
        .contentFont({ weight: FontWeight.Bold })
      MenuItem({
        content: $r('app.string.not_filter'),
        symbolEndIcon: this.selectedLogFilter === 'all' ? new SymbolGlyphModifier($r('sys.symbol.checkmark')) : undefined
      })
        .onClick(() => {
          this.selectedLogFilter = 'all'
        })
      MenuItem({
        content: $r('app.string.information_only'),
        symbolEndIcon: this.selectedLogFilter === 'info' ? new SymbolGlyphModifier($r('sys.symbol.checkmark')) : undefined
      })
        .onClick(() => {
          this.selectedLogFilter = 'info'
        })
      MenuItem({
        content: $r('app.string.warning_only'),
        symbolEndIcon: this.selectedLogFilter === 'warning' ? new SymbolGlyphModifier($r('sys.symbol.checkmark')) : undefined
      })
        .onClick(() => {
          this.selectedLogFilter = 'warning'
        })
      MenuItem({
        content: $r('app.string.error_only'),
        symbolEndIcon: this.selectedLogFilter === 'error' ? new SymbolGlyphModifier($r('sys.symbol.checkmark')) : undefined
      })
        .onClick(() => {
          this.selectedLogFilter = 'error'
        })
    }
  }

  @Builder
  logTipsBuilder() {
  }

}
export default Log

@Builder
export function LogDetailsBuilder(name: string, param: Object){
  LogDetails()
}

@Component
export struct LogDetails {

  @Consume logListData: Array<LogData>
  @State theLogSkipItem: LogData = NullLogData
  // 更多页面栈
  private morePageInfos: NavPathStack = AppStorage.get<NavPathStack>('MoreNavPathStack') as NavPathStack
  private pageInfos: NavPathStack = AppStorage.get<NavPathStack>('NavPathStack') as NavPathStack
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  // 状态栏高度
  @StorageProp('topRectHeight') topRectHeight: number = 0
  // 一级图标色，黑色
  @State icon_primary: ResourceColor = $r('sys.color.icon_primary')
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  //page内顶部标题偏移量
  @Consume curYOffset: number

  controller: RichEditorController = new RichEditorController()
  options: RichEditorOptions = { controller: this.controller }

  build() {
    NavDestination() {
      Stack() {
        // 导航区
        MoreTop({
          title: $r('app.string.Log'),
          needBackButton: true,
          subtitle: `${this.theLogSkipItem.logType} ${timestampToDateTime(this.theLogSkipItem.logTime * 1000)}`,
          icon1: $r('sys.symbol.arrowshape_down_to_line_fill'),
          icon2: $r('sys.symbol.trash_fill'),
          onClick1: () => {
            // 保存按钮
            // 导出单个日志
            EventHub.sendEvent(EventKey.ExportLog, this.theLogSkipItem)
          },
          onClick2: () => {
            // 删除按钮
            const index = this.logListData.findIndex((log => log.LogDetails == this.theLogSkipItem.LogDetails))
            this.logListData.splice(index, 1)
            this.pageInfos.pop()
          }
        }).backgroundColor($r('app.color.background')).zIndex(1).position({ x: 0 })

        Scroll() {
          // 文本显示区域
          Column() {
            Blank().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 6)
            RichEditor(this.options)
              .onReady(() => {
                this.controller.addTextSpan(`${this.theLogSkipItem.LogDetails}`,
                  {
                    style: {
                      fontColor: this.icon_primary,
                      fontSize: 15
                    }
                  })
              })
              .hitTestBehavior(HitTestMode.None)
              .backgroundColor($r('app.color.container_background'))
              .width('100%')
              .margin({ right: PageMargin(this.widthBp, this.heightBp), left: PageMargin(this.widthBp, this.heightBp) })
              .padding({ top: PageMargin(this.widthBp, this.heightBp), bottom: PageMargin(this.widthBp, this.heightBp) })
              .borderRadius(BORDER_RADIUS_20)
          }.height('100%')
          .margin({ right: PageMargin(this.widthBp, this.heightBp), left: PageMargin(this.widthBp, this.heightBp) })
        }
        .edgeEffect(this.uiConfig.isAnimation ? EdgeEffect.Spring : null)//,{alwaysEnabled:true})
        .onDidScroll((xOffset: number, yOffset: number): void => {
          // 累计计算当前父组件滚动在Y轴方向的偏移量
          if (this.uiConfig.isAnimation){
            this.curYOffset += yOffset
          }
          // console.info("yOffset" + this.curYOffset);
        })
      }
    }
    .width('100%')
    .height('100%')
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
    .onBackPressed(() => {
      this.pageInfos.pop()
      this.morePageInfos.pop()
      return true
    })
    .onReady(async (ctx: NavDestinationContext) => {
      // 接收信息
      try {
        const param: LogData = ctx?.pathInfo?.param as LogData
        this.theLogSkipItem = param
        console.log('ClashBox#LogDetail#onReady 版本详情页接收的params：', JSON.stringify(this.theLogSkipItem))
      } catch (e) {
        console.log(`ClashBox#LogDetail#onReady Navigate onReady catch exception: ${JSON.stringify(e)}`)
      }
    })
  }
}

@Extend(Button)
function ButtonStyle() {
  .width(40)
  .height(40)
  .clickEffect({ level: ClickEffectLevel.LIGHT })
  .backgroundColor($r('app.color.settings_container_background'))
}
