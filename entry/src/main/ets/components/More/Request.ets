import { BreakpointState } from "../../common/breakpoint/breakpointsystem"
import { BORDER_RADIUS_20, CONTENT_END_OFFSET_150, TAB_CONTENT_TITLE_HEIGHT } from "../../common/entity/Constants"
import { MoreTop } from "./MoreTopBuilder"
import { hilog } from "@kit.PerformanceAnalysisKit"
import { convertTime, timestampToDateTime } from "../../common/utils/TimeConvertUtil"
import { Nothing } from "../Common/Common"
import { AppConfig, UIConfig } from "../../entryability/AppState"
import { curves } from "@kit.ArkUI"
import { customAnimationUtil } from "../../common/utils/Animation"
import ClashViewModel from "../../entryability/ClashViewModel"
import { ConnectionInfo } from "proxy_core"
import { getConnectionTargetText, getRequestText, getSourceText, getTheSourceText } from "./Connect"
import { ConnectItemDataSource } from "../../common/datasources/ConnectData"
import { NeedClearMoreStack, PageMargin } from "../../common/breakpoint/BreakPoint"
import { Xb_Copy } from "xb_components/src/main/ets/utils/ClipBoardUtil"
import { Xb_ToastUtil } from "xb_components"
import {
  extractQuickRuleTarget,
  QuickRuleAction,
  quickRuleActionLabel
} from "../../common/utils/QuickRuleHelpers"
import { RuleTemplateService } from "../../common/utils/RuleTemplateService"

@Builder
export function RequestBuilder(name: string, param: Object){
  RequestPage()
}

@Component
struct RequestPage {
  @Consume isSecondary: boolean
  @State intervalId: number = 0
  private pageInfos: NavPathStack = AppStorage.get<NavPathStack>('NavPathStack') as NavPathStack
  /* 是否开启 `Index` 页面的前景模糊 */
  @Consume('isEnableIndexForegroundBlur') isEnableIndexForegroundBlur: boolean
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  // 状态栏高度
  @StorageProp('topRectHeight') topRectHeight: number = 0
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('ruleTemplateRevision') ruleTemplateRevision: number = 0
  // 一级图标色，黑色
  @State icon_primary: ResourceColor = $r('sys.color.icon_primary')
  // page内顶部标题偏移量
  @Consume curYOffset: number
  // 列表数据
  @State private requestListData: ConnectItemDataSource = new ConnectItemDataSource()
  @Consume needSearch: boolean
  @Consume @Watch('RequestList') isSearching: boolean
  @Consume @Watch('searchRequest') searchText: string

  private startPolling(): void {
    this.stopPolling()
    if (!this.appConfig.enableRequest) return
    this.intervalId = setInterval(() => {
      void this.getRequest()
    }, 9000)
  }

  private stopPolling(): void {
    if (this.intervalId !== 0) {
      clearInterval(this.intervalId)
      this.intervalId = 0
    }
  }

  private applyQuickRule(item: ConnectionInfo, action: QuickRuleAction): void {
    const target = extractQuickRuleTarget(item.metadata.host, item.metadata.destinationIP)
    if (!target) {
      Xb_ToastUtil.showToast({ message: '未识别到可用的域名或 IP', duration: 1800 })
      return
    }
    const result = RuleTemplateService.addQuickRule(target, action)
    this.ruleTemplateRevision += 1
    void ClashViewModel.loadConfig(true, 'QuickRuleFromRequest')
    Xb_ToastUtil.showToast({
      message: `${result.replaced ? '已更新' : '已添加'}：${target.display} → ${quickRuleActionLabel(action)}`,
      duration: 2000
    })
  }

  @Builder
  QuickRuleMenu(item: ConnectionInfo) {
    Menu() {
      MenuItem({ content: '设为直连（DIRECT）' })
        .onClick(() => this.applyQuickRule(item, 'DIRECT'))
      MenuItem({ content: '设为代理（当前策略组）' })
        .onClick(() => this.applyQuickRule(item, 'MATCH'))
      MenuItem({ content: '设为拦截（REJECT）' })
        .onClick(() => this.applyQuickRule(item, 'REJECT'))
      MenuItem({ content: '复制目标信息' })
        .onClick(() => {
          const target = getConnectionTargetText(item.metadata)
          const summary = `${getRequestText(item.metadata)} | ${(item.chains ?? []).join(' -> ')}`
          Xb_Copy(summary)
          Xb_ToastUtil.showToast({ message: `已复制：${target}`, duration: 1500 })
        })
    }
  }

  async aboutToAppear(): Promise<void> {
    this.requestListData.empty()
    if (this.appConfig.enableRequest) {
      await this.getRequest()
      this.startPolling()
    }
  }

  aboutToDisappear(): void {
    this.stopPolling()
    this.requestListData.empty()
  }

  RequestList() {
    if (this.isSearching) {
      // 暂停计时任务
      this.stopPolling()
    } else {
      // 如果不在搜索，还原请求列表并恢复计时任务
      this.requestListData.restoreData()
      this.startPolling()
    }
  }

  // 请求搜索
  searchRequest(keyword: string) {
    hilog.info(0xFF00, 'Request', `#smartsearchRequest 搜索文本：${this.searchText}`)
    keyword = this.searchText
    if (keyword !== '') {
      hilog.info(0xFF00, 'Request', `#smartsearchRequest 开始搜索，搜索文本：${this.searchText}`)
      this.requestListData.searchData(keyword)
    } else {
      hilog.info(0xFF00, 'Request', `#smartsearchRequest 空搜索文本：${this.searchText}`)
      this.requestListData.restoreData()
      if (!this.isSearching) {
        this.startPolling()
      }
    }
  }

  async getRequest() {
    let requestLatestListData = await ClashViewModel.getRequestList()

    // 合并后去重
    const merged = [...requestLatestListData, ...this.requestListData.getTotslData()]
    const uniqueMap = new Map<string, ConnectionInfo>()
    merged.forEach(item => {
      uniqueMap.set(`${item.id}${item.start}`, item)
    })

    // 转换为数组并按时间排序
    const RequestListData = Array.from(uniqueMap.values()).reverse()
    this.requestListData.pushData(RequestListData)
  }

  build() {
    NavDestination() {
      Stack() {
        // 标题栏
        MoreTop({
            title: $r('app.string.Request'),
            icon1: this.appConfig.enableRequest ? $r('sys.symbol.clean_fill') : undefined,
            icon2: !this.appConfig.enableRequest ? $r('sys.symbol.checkmark_circle') : $r('sys.symbol.checkmark_circle_fill'),
            onClick1: () => {
              this.requestListData.clear()
              ClashViewModel.clearRequestList()
            },
            onClick2: () => {
              // 启用按钮
              this.getUIContext().animateTo({ duration: this.uiConfig.animationSpeed, curve: Curve.Linear }, () => {
                this.appConfig.enableRequest = !this.appConfig.enableRequest
                this.needSearch = this.appConfig.enableRequest
                if (!this.appConfig.enableRequest) {
                  this.stopPolling()
                  this.isSearching = false
                  this.searchText = ''
                  this.requestListData.clear()
                } else {
                  void this.getRequest()
                  this.startPolling()
                }
              })
            }
          })
        // 请求列表
        Column() {
          Blank().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 6)
          // 页面
         if (!this.appConfig.enableRequest) {
            Nothing({
              name: $r('app.string.Request'),
              isNotEnabled: true
            })
          } else if (this.requestListData.totalCount() === 0) {
           Nothing({ name: $r('app.string.Request') })
         } else {
            Scroll() {
              List({ space: 10 }) {
                LazyForEach(this.requestListData, (item: ConnectionInfo, index: number) => {
                  ListItem() {
                    Row() {
                      Column() {
                        Text(getRequestText(item.metadata))
                          .fontWeight(FontWeight.Bold)
                          .margin({ bottom: 2 })
                          .fontSize(17)
                        Flex({
                          alignContent: FlexAlign.Start,
                          direction: FlexDirection.Row,
                          wrap: FlexWrap.Wrap,
                        }) {
                          ForEach(item.chains, (c: string) => {
                            Text(c)
                              .smallText()
                          })
                          Text(getTheSourceText(item).toString())
                            .smallText()
                          Text('·')
                            .smallText()
                          Text(timestampToDateTime(getSourceText(item)))
                            .smallText()
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button({ type: ButtonType.Circle, stateEffect: true }) {
                        SymbolGlyph($r('sys.symbol.dot_grid_2x2'))
                          .fontSize(18)
                          .fontColor([this.icon_primary])
                      }
                      .width(36)
                      .height(36)
                      .margin({ left: 8 })
                      .backgroundColor($r('app.color.settings_container_background'))
                      .bindMenu(this.QuickRuleMenu(item))
                    }
                    .width('100%')
                    .padding(12)
                    .justifyContent(FlexAlign.Center)
                    .width('100%')
                    .backgroundColor($r('app.color.container_background'))
                    .borderRadius(BORDER_RADIUS_20)
                    .onClick(() => {
                      const target = getConnectionTargetText(item.metadata)
                      const summary = `${getRequestText(item.metadata)} | ${(item.chains ?? []).join(' -> ')}`
                      Xb_Copy(summary)
                      Xb_ToastUtil.showToast({ message: `已复制：${target}`, duration: 1500 })
                    })
                  }.width('100%')
                  .transition(customAnimationUtil.isScaleTranFast(index, this.uiConfig))
                })
              }.width('100%')
              .height('100%')
              .cachedCount(5, true)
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
      }
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
    .onShown(() => {
      // 启用请求记录时开放顶栏实时搜索
      this.needSearch = this.appConfig.enableRequest
    })
    .onWillHide(() => {
      this.needSearch = false
      this.isSearching = false
      this.searchText = ''
    })
    .onBackPressed(() => {
      if(this.isSearching) {
        this.isSearching = false
        this.searchText = ''
        return true
      }
      if (NeedClearMoreStack(this.widthBp, this.heightBp)) {
        this.pageInfos.clear()
        this.isSecondary = false
        return false
      } else {
      //  this.isSecondary = false
        return false
      }
    })
  }
}

export default RequestPage

@Extend(Text)
function smallText() {
  .textOverflow({ overflow: TextOverflow.Ellipsis })
  .fontWeight(FontWeight.Normal)
  .fontSize(15)
  .maxLines(1)
}
