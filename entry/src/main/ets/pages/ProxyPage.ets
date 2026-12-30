import {
  TAB_CONTENT_TITLE_HEIGHT,
  BIND_SHEET_CONTAINER_HEIGHT,
  TAB_CONTENT_TITLE_FONT_SIZE,
  BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
} from '../common/entity/Constants'
import { hilog } from '@kit.PerformanceAnalysisKit'
import ProxyGroupItem from '../components/Proxy/ProxyGroupItem'
import ProxyArrangement from '../components/Proxy/ProxyArrangement'
import { ProxyGroupItemDataSource, ProxyItem, ProxyItemDataSource } from '../common/datasources/ProxyData'
import ClashViewModel from '../entryability/ClashViewModel'
import { ClashConfig, Profile, ProxyGroup, ProxySort, ProxyType } from 'proxy_core'
import { EventHub, EventKey } from '../common/EventHub'
import { AppConfig, ProxyGroupType, UIConfig } from '../entryability/AppState'
import { curves, PromptAction } from '@kit.ArkUI'
import { ProviderPage } from '../components/Proxy/Provider'
import { indexController } from './Index'
import { customAnimationUtil } from '../common/utils/Animation'
import { ButtonBuilder, icon_tertiary, Nothing, RightDownButton } from '../components/Common/Common'
import { StylesEdit } from '../components/Proxy/StylesEdit'
import { PopTips, PopupBuilder } from '../components/Start/Popup'
import { deviceInfo } from '@kit.BasicServicesKit'
import { TabBarVertical, TabContentTitleMargin } from '../common/breakpoint/BreakPoint'
import { TopBar } from '../components/Common/TopBar'
import { getResourceString } from '../common/utils/ResourceStringUtil'
import { RoundButton } from '../components/Common/RoundButton'
import { cardManager } from '../common/utils/CardManageUtil'
import { Xb_TabBarVertical, Xb_ToastUtil } from 'xb_components'
import { NodeQualityResult } from '../common/utils/NodeQualityService'
import { isImmersiveMaterialActive } from '../common/utils/ImmersiveMaterialUtil'
import { NodeDelayResult } from '../common/utils/NodeDelayRunner'
import {
  extractQuickRegionFilters,
  filterAvailableProxyItems,
  filterProxyItemsByQuery,
  pickFastestProxyItem,
  RegionFilterChip
} from '../common/utils/NetworkSafeguardUtil'


// 定义日志组件名
const componentName: string = 'ProxyPage'
// 一级文本色，黑色
const font_primary: ResourceColor = $r('sys.color.font_primary')
// 一级图标色，黑色
const icon_primary: ResourceColor = $r('sys.color.icon_primary')
// 二级图标色，深灰色
const icon_secondary: ResourceColor = $r('sys.color.icon_secondary')
// 二级文本色，深灰色
const font_secondary: ResourceColor = $r('sys.color.font_secondary')
// 一级文本反色，白色
const font_on_primary: ResourceColor = $r('sys.color.font_on_primary')
// 卡片颜色
const container_background: ResourceColor = ($r('app.color.container_background'))

@Entry
@Component
struct ProxyPage {

  /** 是否开启 `Index` 页面的前景模糊 */
  @Consume('isEnableIndexForegroundBlur') isEnableIndexForegroundBlur: boolean
  // 所有子组件在容器内的对齐方式
  @Consume('stackAlignContentAlignment') stackAlignContentAlignment: Alignment
  /** 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor

  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  // 导航条区域的高度
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0
  // 代理启动持续的时间
  @StorageProp('proxyStartingDuration') proxyStartingDuration: string = ''
  /* 当前设备`height`是否符合(320vp< height <= 500vp) */
  @StorageLink('isLandscapePhone') isLandscapePhone: boolean = false
  // 是否需要改变节点排列顺序
  @StorageLink('SortChange') needChangeSort: boolean = false
  @StorageLink('nodeDelayBatchRunning') nodeDelayBatchRunning: boolean = false
  @StorageLink('nodeDelayBatchProgress') nodeDelayBatchProgress: string = '0/0'
  @StorageLink('nodeQualityTestRunning') nodeQualityTestRunning: boolean = false
  @StorageLink('nodeQualityTestProgress') nodeQualityTestProgress: string = '0/0'
  // 窗口模式
  @StorageProp('WindowMode') windowMode: boolean = false
  // 节点搜索栏状态
  @State isSearchExpanded: boolean = false
  @State proxySearchKeyword: string = ''
  @State onlyAvailableNodes: boolean = false
  // 半模态页
  @State isShowProxyBindSheet: boolean = false
  @Consume isSmallSquareScreen: boolean
  // 是否要打开样式编辑
  @State isStylesEdit: boolean = false
  // 收藏显示判定
  @Provide showStart: boolean = false
  // 代理页延迟按钮气泡提示
  @Consume isShowDelayPop: boolean
  // px外屏
  @Consume isPXSecScreen: boolean
  // 代理启动按钮状态
  @Consume proxyEnabled: boolean
  // 是否滚动
  @Consume isRolling: boolean

  // 定义ProxyArrangementSelected的值便于切换分组方式
  @State ProxyArrangementSelected: string = 'ProxyArrangementSelected1';
  @State ProxyArrangementChecked: boolean = true;

  // 定义ProxyGroupItemSelected的值便于切换布局方式
  @Provide ProxyGroupItemSelected: string = 'ProxyGroupItemSelectedWide'
  @State ProxyGroupItemChecked: boolean = true;
  ProxyGroupItemChecked1: boolean = false;
  @State currentRadioValue1: number = 0 // 分组方式切换
  @State currentRadioValue2: number = 0 // 排列方式切换
  @State currentRadioValue3: number = 0 // 卡片尺寸切换

  /*节点相关数据以及排序 */
  @Consume('currentProfile') currentProfile: Profile | null
  // 代理数据(懒加载)
  @Consume proxyGroups: ProxyGroupItemDataSource
  @Consume proxyLazyItems: ProxyItemDataSource
  @Consume paddingButtom: number | Resource
  // 当前代理分组
  @Consume currentProxyIndex: number
  @Consume curOffsetRemain: number
  // page内顶部标题偏移量
  @Consume curYOffset: number
  // px外屏隐藏top和tab偏移
  @Consume heightTop: number

  @StorageLink('favoriteProxys') favoriteProxys: Map<string, string> = new Map<string, string>([])
  @StorageLink('clashConfig') clashConfig: ClashConfig = new ClashConfig()
  // 代理节点Swiper控制器
  private SwiperController: SwiperController = new SwiperController()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  // 代理分组tabs控制器
  private ListScroller: Scroller = new Scroller()


  build() {
    Stack() {
      // 标题栏
      if (!this.isPXSecScreen) {
        Row({ space: 12 }) {
          TopBar({
            title: getResourceString($r('app.string.Proxy'), this),
            titleFontSize: this.curYOffset < 0 ? TAB_CONTENT_TITLE_FONT_SIZE - this.curYOffset / 100 : TAB_CONTENT_TITLE_FONT_SIZE,
            iconSize: this.windowMode ? 18 : (this.curYOffset < 0 ? 24 - this.curYOffset / 100 : 24),
            icons: [
              $r('sys.symbol.magnifyingglass'),
              $r('sys.symbol.heart_slash'),
              $r('sys.symbol.puzzle'),
              $r('sys.symbol.square_and_pencil')
            ],
            // 展开/收起节点搜索栏
            onFClick: () => {
              this.isSearchExpanded = !this.isSearchExpanded
              if (!this.isSearchExpanded) {
                this.proxySearchKeyword = ''
                this.onlyAvailableNodes = false
              }
            },
            // 一键取消所有收藏按钮
            onSClick: () => {
              this.favoriteProxys.clear()
              this.showStart = true
              Xb_ToastUtil.showToast({ message: $r('app.string.uncollected_all_tip') })
            },
            // 提供者按钮
            onTClick: () => {
              this.isStylesEdit = false
              this.isShowProxyBindSheet = true
              this.isEnableIndexForegroundBlur = true
            },
            // 编辑图标
            onFoClick: () => {
              this.isStylesEdit = true
              this.isShowProxyBindSheet = true
              this.isEnableIndexForegroundBlur = true
            }
          })
        }
        .zIndex(1)
        .position({x: 0, y:this.isRolling && this.isSmallSquareScreen ? this.heightTop : 0})
        .alignItems(this.windowMode ? VerticalAlign.Top : VerticalAlign.Center)
        .width('100%')
        .transition(customAnimationUtil.isSlide(0, this.uiConfig))
        .backgroundColor($r('app.color.background'))
        .height(this.curYOffset < 0 ? TAB_CONTENT_TITLE_HEIGHT - this.curYOffset : TAB_CONTENT_TITLE_HEIGHT)
      }

      if (this.proxyGroups.totalCount() == 0) {
        Nothing({ name: $r('app.string.None_Proxy') })
      } else {
        Stack({ alignContent: this.stackAlignContentAlignment }) {
          Column() {
            if (!this.isPXSecScreen) {
              Blank().height((this.isRolling && this.isSmallSquareScreen) ? this.heightTop : TAB_CONTENT_TITLE_HEIGHT)
            }
            if (this.isSearchExpanded && !this.isPXSecScreen) {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.magnifyingglass'))
                    .fontSize(18)
                    .fontColor([$r('sys.color.icon_secondary')])
                  TextInput({ text: this.proxySearchKeyword, placeholder: '搜索节点名称或协议（支持空格多关键词）' })
                    .layoutWeight(1)
                    .height(36)
                    .backgroundColor(Color.Transparent)
                    .fontSize(14)
                    .placeholderFont({ size: 13 })
                    .padding({ left: 0, right: 0 })
                    .onChange((value: string) => {
                      this.proxySearchKeyword = value
                    })
                  if (this.proxySearchKeyword.trim().length > 0) {
                    Text(this.currentGroupMatchBadge())
                      .fontSize(12)
                      .fontColor(this.icon_emphasize)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(8)
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                    SymbolGlyph($r('sys.symbol.xmark_circle'))
                      .fontSize(18)
                      .fontColor([$r('sys.color.icon_secondary')])
                      .onClick(() => {
                        this.proxySearchKeyword = ''
                      })
                  }
                }
                .width('100%')
                .height(42)
                .padding({ left: 12, right: 12 })
                .borderRadius(21)
                .backgroundColor($r('app.color.container_background'))

                Scroll() {
                  Row({ space: 6 }) {
                    // 一键选最快节点（遵循当前搜索/地区筛选）
                    Text('⚡ 选最快')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.icon_emphasize)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(14)
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                      .onClick(() => {
                        void this.selectFastestInCurrentGroup()
                      })

                    // 仅看可用节点开关（隐藏超时与未测速节点）
                    Text(this.onlyAvailableNodes ? `仅看可用 ${this.currentGroupAvailableCount()}` : '仅看可用')
                      .fontSize(12)
                      .fontWeight(this.onlyAvailableNodes ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.onlyAvailableNodes ? Color.White : $r('sys.color.font_secondary'))
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(14)
                      .backgroundColor(this.onlyAvailableNodes ? '#20A464' : $r('app.color.container_background'))
                      .onClick(() => {
                        this.onlyAvailableNodes = !this.onlyAvailableNodes
                      })

                    if (this.currentGroupRegionChips().length > 0) {
                      Text('全部')
                        .fontSize(12)
                        .fontWeight(this.proxySearchKeyword.trim().length === 0 ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.proxySearchKeyword.trim().length === 0 ? Color.White : $r('sys.color.font_secondary'))
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(14)
                        .backgroundColor(this.proxySearchKeyword.trim().length === 0 ?
                          this.icon_emphasize : $r('app.color.container_background'))
                        .onClick(() => {
                          this.proxySearchKeyword = ''
                        })
                      ForEach(this.currentGroupRegionChips(), (chip: RegionFilterChip) => {
                        Text(`${chip.label} ${chip.count}`)
                          .fontSize(12)
                          .fontWeight(this.proxySearchKeyword.trim().toLowerCase() === chip.query.toLowerCase() ?
                            FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.proxySearchKeyword.trim().toLowerCase() === chip.query.toLowerCase() ?
                            Color.White : $r('sys.color.font_secondary'))
                          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                          .borderRadius(14)
                          .backgroundColor(this.proxySearchKeyword.trim().toLowerCase() === chip.query.toLowerCase() ?
                            this.icon_emphasize : $r('app.color.container_background'))
                          .onClick(() => {
                            if (this.proxySearchKeyword.trim().toLowerCase() === chip.query.toLowerCase()) {
                              this.proxySearchKeyword = ''
                            } else {
                              this.proxySearchKeyword = chip.query
                            }
                          })
                      }, (chip: RegionFilterChip) => `${chip.label}_${chip.count}`)
                    }
                  }
                  .padding({ right: 4 })
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .width('100%')
              .padding({
                left: TabContentTitleMargin(this.widthBp, this.heightBp),
                right: TabContentTitleMargin(this.widthBp, this.heightBp),
                top: 2,
                bottom: 6
              })
            }
            Scroll() {
              // 标签分组页 start
              Column() {
                // 根据ProxyArrangementSelected的状态决定是否显示
                if (this.appConfig.proxyGroupType === ProxyGroupType.Tabs) {
                  // 代理分组List Start
                  List({ scroller: this.ListScroller, initialIndex: this.currentProxyIndex }) {
                    LazyForEach(this.proxyGroups, (group: ProxyGroup, index: number) => {
                      this.TabBuilder(group.name, index)
                    }, (item: ProxyGroup) => item.name)
                  }
                  .height(55)
                  .width('100%')
                  .scrollBar(BarState.Off)
                  .listDirection(Axis.Horizontal)

                  //此处可以直接用tabs懒加载+swiper懒加载并行实现 tabs start
                  /* Tabs({ barPosition: BarPosition.Start,index:this.currentProxyIndex, controller: this.tabsController }) {
                     LazyForEach(this.proxyGroups, (group: ProxyGroup, index: number) => {
                       TabContent().tabBar(this.TabBuilder(group.name, index))
                     }, (item: ProxyGroup) => item.name)
                   }
                   .barMode(BarMode.Scrollable)
                   .height(55)
                   .width('100%')
                   .animationDuration(this.uiConfig.animationSpeed)
                   .fadingEdge(false)
                   .scrollable(false)*/
                  // 代理分组tabs End

                  // 代理节点Swiper Start
                  Swiper(this.SwiperController) {
                    LazyForEach(this.proxyGroups, (group: ProxyGroup, index: number) => {
                      ProxyGroupItem({
                        proxyGroup: index,
                        proxyitems: group.proxies as ProxyItem[] ?? [],
                        ProxyGroupItemSelected: this.appConfig.proxyCardSize,
                        disabled: group.type !== ProxyType.Selector,
                        selectedProxy: this.getSelectedProxyName(group),
                        searchKeyword: this.proxySearchKeyword,
                        onlyAvailable: this.onlyAvailableNodes,
                        OnProxyChange: (item) => {
                          return this.changeProxy(group.name, item)
                        }
                      })
                        .width('100%')
                        .height('100%')
                        .padding({
                          bottom: this.isPXSecScreen || (this.isSmallSquareScreen && this.isRolling) ? 0 :
                            !this.uiConfig.isBlurr ? CONTENT_END_OFFSET_150 - 100 : CONTENT_END_OFFSET_150 - 50
                        })
                      // .onAppear(() => {
                      //promptAction.showToast({message: `当前选中：${this.currentProfile?.getSelectedProxy(group) ?? ""}`, duration: 2000 })
                      //  hilog.info(0xFF00, "ProxyPageGroupTag", "#onAppear %{public}s", group.proxies.toString())
                      // hilog.info(0xFF00, "ProxyPageGroupTag", "#onAppear hidden: %{public}s %{public}d", group.hidden, index)
                      //})
                      // .onDisAppear(() => {
                      //   hilog.info(0xFF00, "ProxyPageGroupTag", "#onDisAppear %{public}s", group.toString())
                      // })
                    }, (item: ProxyGroup) => `${this.appConfig.currentProfileId}|${item.name}`)
                  }
                  .index(this.currentProxyIndex)
                  .loop(false)
                  .effectMode(EdgeEffect.None)
                  .nestedScroll(SwiperNestedScrollMode.SELF_FIRST)
                  .cachedCount(0)
                  .indicator(false)
                  .alignSelf(ItemAlign.Center)
                  .onGestureSwipe((index: number, extraInfo: SwiperAnimationEvent) => {
                    hilog.info(0xFF00, "ProxyPagePanTag", "currentOffset: %{private}d", extraInfo.currentOffset)
                    this.getUIContext().animateTo({ duration: this.uiConfig.animationSpeed }, () => {
                      // 当主tab栏竖排时不触发切换
                      // hilog.info(0xFF00, "ProxyLandscapeTag", "tab栏竖排状态: %{public}s", this.compVertical.value)
                      // hilog.info(0xFF00, "ProxyLandscapeTag", "手机横屏状态状态: %{public}s", this.isLandscapePhone)
                      if (TabBarVertical(this.widthBp, this.heightBp)) {
                        if (this.currentProxyIndex === 0 && extraInfo.currentOffset > 79) {
                          indexController.changeIndex(0)
                        } else if (this.currentProxyIndex === this.proxyGroups.totalCount() - 1 &&
                          extraInfo.currentOffset < -79) {
                          indexController.changeIndex(2)
                        }
                      }
                    })
                  })
                  .onAnimationStart((index: number, targetIndex: number) => {
                    this.getUIContext().animateTo({ duration: this.uiConfig.animationSpeed }, () => {
                      this.ListScroller.scrollToIndex(targetIndex)
                      //  this.tabsController.changeIndex(targetIndex)
                      this.currentProxyIndex = targetIndex
                      if (this.currentProfile) {
                        this.currentProfile.currentGroupName = this.proxyGroups.getData(this.currentProxyIndex).name
                        ClashViewModel.updateProfile(this.currentProfile)
                      }
                    })
                  })

                  // 代理节点Swiper End
                }
                // 标签分组页 End
                // 列表分组页 Start
                else if (this.appConfig.proxyGroupType === ProxyGroupType.List) {
                  ProxyArrangement({
                    searchKeyword: this.proxySearchKeyword,
                    onlyAvailable: this.onlyAvailableNodes
                  })
                    .padding({ bottom: !this.uiConfig.isBlurr ? 20 : 50 })
                }
              }.width('100%')
              .height('100%')
              .alignItems(HorizontalAlign.Center)

              // 列表排列页 End
            }
            .width('100%')
            .height('100%')
            .scrollBar(BarState.Off)
            .enableScrollInteraction(this.isPXSecScreen ? false : true)
            .edgeEffect(this.uiConfig.isAnimation ? EdgeEffect.Spring : null)
            .padding({
              left: TabContentTitleMargin(this.widthBp, this.heightBp),
              right: TabContentTitleMargin(this.widthBp, this.heightBp)
            })
            .onDidScroll((xOffset: number, yOffset: number, scrollState: ScrollState): void => {
              // 累计计算当前父组件滚动在Y轴方向的偏移量
              if (this.uiConfig.isAnimation) {
                this.curYOffset += yOffset
              }
              // hilog.info(0xFF00, "ProxyPageTag", "yOffset: %{public}d", this.curYOffset)
            })
            .onScrollFrameBegin((offset: number) => {
              this.curOffsetRemain += offset
              if (offset > 0) {
                this.isRolling = true
              } else if (offset < 0) {
                this.isRolling = false
                this.curOffsetRemain = 0
              }
              // console.info("offsetRemain:" + offset + '/' + this.curOffsetRemain);
              return { offsetRemain: offset }
            })
          }

          // 悬浮代理测速按钮 START — 按位置选择转场与按钮顺序，三元简化判断
          if (!this.isPXSecScreen && this.uiConfig.isFloatButtonVisible) {
            Row({ space: 7 }) {
              // 判断是否需要显示启动按钮
              if (this.uiConfig.buttonPositionIndex !== 1 &&
                this.uiConfig.needProxyStart &&
                this.uiConfig.tabStyle == 'custom') {
                // 左侧按钮
                if (this.uiConfig.buttonPositionIndex === 2) {
                  this.startButton()
                }
                this.experienceButton()
                // 右侧按钮
                if (this.uiConfig.buttonPositionIndex === 0) {
                  this.startButton()
                }
              } else {
                this.experienceButton()
              }
            }.height(50)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(Color.Transparent)
            .transition(customAnimationUtil.getFloatButtonTransition(this.uiConfig, this.uiConfig.buttonPositionIndex))
            .margin({
              bottom: Xb_TabBarVertical(this.widthBp, this.heightBp) || this.uiConfig.tabStyle == 'custom' ?
                15 :
                (isImmersiveMaterialActive(this.uiConfig.isBlurr) ?
                  (this.bottomRectHeight > 0 ? this.bottomRectHeight + 79 : 99) :
                  (this.bottomRectHeight == 0 ? 85 : this.bottomRectHeight + 63.5)),
              right: (this.uiConfig.tabStyle == 'float' &&
                !Xb_TabBarVertical(this.widthBp, this.heightBp) &&
                isImmersiveMaterialActive(this.uiConfig.isBlurr) &&
                this.uiConfig.needProxyStart &&
                this.uiConfig.buttonPositionIndex === 0) ?
                86 : $r('app.integer.vp_proxy_start_button_left_right_margin'),
              left: (this.uiConfig.tabStyle == 'float' &&
                !Xb_TabBarVertical(this.widthBp, this.heightBp) &&
                isImmersiveMaterialActive(this.uiConfig.isBlurr) &&
                this.uiConfig.needProxyStart &&
                this.uiConfig.buttonPositionIndex === 2) ?
                86 : $r('app.integer.vp_proxy_start_button_left_right_margin')
            })
          }
          // 悬浮代理测速按钮 END
        }
        .backgroundColor($r('app.color.background'))
        .width('100%')
        .height('100%')
        // 主体 END
      }
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Top)
    // 半模态页
    .bindSheet($$this.isShowProxyBindSheet, this.ProxyBindSheet(), {
      detents: [BIND_SHEET_CONTAINER_HEIGHT, SheetSize.LARGE,],
      backgroundColor: $r('app.color.background'),
      dragBar: false,
      scrollSizeMode: ScrollSizeMode.CONTINUOUS,
      preferType: SheetType.CENTER,
      onWillDismiss: () => {
        this.isShowProxyBindSheet = false
        this.isEnableIndexForegroundBlur = false
        setTimeout(() => {
          this.isStylesEdit = false
        }, 20)
      },
      onWillSpringBackWhenDismiss: () => {} // 注册回调，防止反向回弹
    })
  }

  /** 快速一键测试：全节点并发可达性 + 最多5个候选、最多3个成功精测。 */
  @Builder
  experienceButton() {
    Column() {
      if (this.nodeQualityTestRunning || this.nodeDelayBatchRunning) {
        Row({ space: 6 }) {
          LoadingProgress().width(18).height(18).color(this.icon_emphasize)
          Text(this.compactExperienceProgress())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([$r('sys.color.icon_secondary')])
        }
        .height(44)
        .padding({ left: 12, right: 12 })
        .borderRadius(22)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundBlurStyle(this.uiConfig.isBlurr ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
        .backgroundColor(this.uiConfig.isBlurr ? Color.Transparent : $r('app.color.background'))
        .border({ width: 0.6, color: $r('sys.color.comp_divider') })
        .shadow({
          radius: 16,
          offsetY: 4,
          color: $r('app.color.shadow_button'),
          type: ShadowType.COLOR
        })
      } else if (this.uiConfig.tabStyle == 'float') {
        Row() {
          SymbolGlyph($r('sys.symbol.network_acceleration'))
            .fontSize(25).fontColor([icon_tertiary])
        }
        .borderRadius(25)
        .size({ width: 50, height: 50 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundBlurStyle(this.uiConfig.isBlurr ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
        .backgroundColor(this.uiConfig.isBlurr ? Color.Transparent : $r('app.color.background'))
        .border({ width: 0.6, color: $r('sys.color.comp_divider') })
        .shadow({
          radius: 16,
          offsetY: 4,
          color: $r('app.color.shadow_button'),
          type: ShadowType.COLOR
        })
      } else if (this.uiConfig.buttonPositionIndex === 1 || !this.uiConfig.needProxyStart) {
        RoundButton({ needMargin: false, Icon2: $r('sys.symbol.network_acceleration') })
      } else {
        ButtonBuilder({ enableClick: false, icon: $r('sys.symbol.network_acceleration') })
          .offset({ y: 3 })
      }
    }
    .bindPopup(!!this.isShowDelayPop, {
      builder: PopupBuilder(this, PopTips[3], () => {
        this.isShowDelayPop = false
      }),
      onWillDismiss: false,
      autoCancel: false
    })
    .onClick(() => {
      if (this.nodeQualityTestRunning || this.nodeDelayBatchRunning) {
        void this.stopRunningExperienceTest()
      } else {
        void this.startQuickBatchDelayTest()
      }
    })
    .id('DailyExperienceBatchButton')
    .accessibilityText(this.nodeQualityTestRunning || this.nodeDelayBatchRunning ?
      `测速中 ${this.compactExperienceProgress()}，点击停止` : '一键延迟测速')
  }

  private lookupNodeDelay = (name: string): number => {
    const result = ClashViewModel.delayMap.get(name)
    if (!result) return 0
    if (result.status === 'ok' && result.delay > 0) return result.delay
    if (result.status === 'timeout' || result.status === 'error') return -1
    return 0
  }

  private currentGroupMatchBadge(): string {
    const group = this.proxyGroups.getData(this.currentProxyIndex)
    const items = (group?.proxies as ProxyItem[] | undefined) ?? []
    const queried = filterProxyItemsByQuery(items, this.proxySearchKeyword)
    const matched = filterAvailableProxyItems(queried, this.onlyAvailableNodes, this.lookupNodeDelay).length
    return `${matched}/${items.length}`
  }

  private currentGroupAvailableCount(): number {
    const group = this.proxyGroups.getData(this.currentProxyIndex)
    const items = (group?.proxies as ProxyItem[] | undefined) ?? []
    const queried = filterProxyItemsByQuery(items, this.proxySearchKeyword)
    return filterAvailableProxyItems(queried, true, this.lookupNodeDelay).length
  }

  private async selectFastestInCurrentGroup(): Promise<void> {
    const group = this.proxyGroups.getData(this.currentProxyIndex)
    if (!group || !this.currentProfile) {
      Xb_ToastUtil.showToast({ message: '当前分组尚未加载完成', duration: 2000 })
      return
    }
    if (group.type !== ProxyType.Selector) {
      Xb_ToastUtil.showToast({ message: '当前分组为自动策略组，无需手动选节点', duration: 2000 })
      return
    }
    const items = (group.proxies as ProxyItem[] | undefined) ?? []
    const fastest = pickFastestProxyItem(items, this.proxySearchKeyword, this.lookupNodeDelay)
    if (!fastest) {
      Xb_ToastUtil.showToast({ message: '暂无可用延迟数据，请先点右下角一键测速', duration: 2200 })
      return
    }
    const fastestDelay = this.lookupNodeDelay(fastest.name) || fastest.latency
    const switched = await this.changeProxy(group.name, fastest)
    if (switched) {
      this.appConfig.currentProxyName = fastest.name
      this.appConfig.currentProxyItem = fastest
      Xb_ToastUtil.showToast({
        message: `已切换至最快节点：${fastest.name}（${fastestDelay}ms）`,
        duration: 2200
      })
    } else {
      Xb_ToastUtil.showToast({ message: '切换最快节点失败，请重试', duration: 2000 })
    }
  }

  private currentGroupRegionChips(): RegionFilterChip[] {
    const group = this.proxyGroups.getData(this.currentProxyIndex)
    const items = (group?.proxies as ProxyItem[] | undefined) ?? []
    return extractQuickRegionFilters(items, 8)
  }

  private compactExperienceProgress(): string {
    if (this.nodeDelayBatchRunning) {
      return this.nodeDelayBatchProgress ? `测速 ${this.nodeDelayBatchProgress}` : '测速中'
    }
    const raw = this.nodeQualityTestRunning ? this.nodeQualityTestProgress : this.nodeDelayBatchProgress
    if (!raw) return '测速中'
    const parts = raw.split(' · ')
    if (parts.length >= 2) {
      return parts[0].replace('连通性', '测速').replace('快速实测', '测速')
    }
    return raw.length > 12 ? raw.substring(0, 12) : raw
  }

  private async stopRunningExperienceTest(): Promise<void> {
    await ClashViewModel.cancelDailyExperienceTest()
    Xb_ToastUtil.showToast({ message: '已停止测速', duration: 2000 })
  }

  /** 一键延迟测速：点击直接并发测全组节点延迟，逐个实时刷新结果，不弹确认框、不跑额外带宽精测。 */
  private async startQuickBatchDelayTest(): Promise<void> {
    if (this.nodeQualityTestRunning || this.nodeDelayBatchRunning) return
    if (!ClashViewModel.vpnStarted) {
      Xb_ToastUtil.showToast({ message: '请先启动VPN' })
      return
    }
    const group = this.proxyGroups.getData(this.currentProxyIndex)
    if (!group || !this.currentProfile) {
      Xb_ToastUtil.showToast({ message: '当前分组尚未加载完成' })
      return
    }
    try {
      const results = await ClashViewModel.runQuickBatchDelayTest(
        this.currentProfile, group, group.proxies as ProxyItem[])
      const okResults = results.filter((item: NodeDelayResult): boolean => item.status === 'ok')
      if (results.length === 0) {
        Xb_ToastUtil.showToast({ message: '当前分组暂无可测节点', duration: 2000 })
        return
      }
      if (okResults.length === 0) {
        Xb_ToastUtil.showToast({
          message: `测速完成：0/${results.length} 可用，请检查当前网络或订阅节点`,
          duration: 3000
        })
        return
      }
      const fastest = okResults.reduce((best: number, item: NodeDelayResult): number =>
        Math.min(best, item.delay), okResults[0].delay)
      Xb_ToastUtil.showToast({
        message: `测速完成：${okResults.length}/${results.length} 可用，最快 ${fastest}ms`,
        duration: 2500
      })
    } catch (error) {
      const msg = (error as Error).message || '延迟测速失败'
      if (msg !== '测速已停止') {
        Xb_ToastUtil.showToast({ message: msg, duration: 2500 })
      }
    }
  }
  // 开始按钮
  @Builder
  startButton() {
    RoundButton({
      needMargin: false,
      Icon1: $r('sys.symbol.pause'),
      Icon2: $r('sys.symbol.play_fill'),
      Switch: this.proxyEnabled,
      SubText: this.proxyStartingDuration
    })
      .onClick(async () => {
        // 触发代理启动事件
        EventHub.sendEvent(EventKey.ChangeProxy)
      })
      .bindPopup(!!this.uiConfig.ShowStartPop, {
        builder: PopupBuilder(this, PopTips[0], () => {
          this.uiConfig.ShowStartPop = false
        }),
        onWillDismiss: false,
        autoCancel: false
      })
  }
  // 标题按钮
  @Builder
  ButtonBuilder(icons: Resource, onCheck: () => void ) {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      SymbolGlyph(icons)
        .fontSize(24)
        .fontColor([icon_primary])
    }
    .width(40)
    .height(40)
    .backgroundColor($r('app.color.settings_container_background'))
    .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
    .onClick(() => {
      onCheck()
    })
    .transition(customAnimationUtil.isSlide(100, this.uiConfig))
  }
  // 标签列表样式标签
  @Builder
  TabBuilder(title: ResourceStr, targetIndex: number) {
    Column() {
      Flex({
        direction: FlexDirection.Row,
        justifyContent: FlexAlign.Center,
        alignItems: ItemAlign.Center
      })
      {
        Text(`${title}`) // ${targetIndex}
          .fontColor(this.currentProxyIndex === targetIndex ? font_on_primary : font_secondary)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({left: 6, right: 6})
          .fontSize(14)
          .maxLines(1)
      }
      .constraintSize({minWidth: 86})
      .borderRadius(BORDER_RADIUS_20)
      .height(this.currentProxyIndex === targetIndex ? 36 : 32)
      .backgroundColor(this.currentProxyIndex === targetIndex ? this.icon_emphasize : container_background)
    }
    .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
    .height(55)
    .margin({ right: 8, bottom: 10 })
    .onClick(() => {
      this.getUIContext().animateTo({ duration: this.uiConfig.animationSpeed }, () => {
        this.currentProxyIndex = targetIndex
      })
      this.SwiperController.changeIndex(targetIndex, this.uiConfig.animationSpeed != 0 ? true : false)
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
  }
  // 半模态页面
  @Builder
  ProxyBindSheet() {
    Column() {
      if (this.isStylesEdit) {
        // 样式编辑
        StylesEdit()
      } else {
        // 提供者
        ProviderPage()
      }
    }
    .width('100%')
  }

  aboutToAppear(): void {
    hilog.info(0xB000, componentName, `#aboutToAppear`)
    this.isShowDelayPop = this.uiConfig.ShowDelayPop
    /*if (this.currentProfile) {
      let tabIndex = this.theProxyGroups.findIndex((d) => d.name == this.currentProfile?.currentGroupName)
      setTimeout(() => {
        if (tabIndex > -1 && this.currentProxyIndex === 0) {
          this.ListScroller.scrollToIndex(tabIndex)
          this.currentProxyIndex = tabIndex
          this.SwiperController.changeIndex(this.currentProxyIndex)
        } else {
          this.ListScroller.scrollToIndex(this.currentProxyIndex)
          this.SwiperController.changeIndex(this.currentProxyIndex)
        }
      }, 200)
    }*/
  }

  aboutToDisappear() {
    this.uiConfig.ShowDelayPop = this.isShowDelayPop
  }

  async changeProxy(group: string, item: ProxyItem): Promise<boolean> {
    console.debug(`FavoriteProxy [ProxyPage] Group：${group} node: ${item.name}`)
    if (this.currentProfile) {
      const switched = await ClashViewModel.changeProxy(this.currentProfile, group, item.name)
      if (!switched) return false
      // 首选项持久化存储并实时同步到桌面卡片
      cardManager.setSelectedProxyNode(this.currentProfile, group, item.name)
      cardManager.pushCartCurrentProxyName(item.name)
      const knownDelay = this.lookupNodeDelay(item.name)
      if (knownDelay > 0) {
        cardManager.pushCartDelay(knownDelay)
      }
      return true
    }
    return false
  }

  /**
   * Prefer the local optimistic selection for the group that was just tapped.
   * The profile repository is updated after the core RPC completes, so using
   * getSelectedProxy() alone briefly feeds the previous node back into a
   * rebuilt ProxyGroupItem during rapid taps.
   */
  private getSelectedProxyName(group: ProxyGroup): string {
    const optimistic = this.appConfig.currentProxyItem
    if (optimistic && optimistic.g === group.name && this.appConfig.currentProxyName) {
      return this.appConfig.currentProxyName
    }
    return this.currentProfile?.getSelectedProxy(group) ?? this.appConfig.currentProxyName ?? ''
  }

}

export default ProxyPage


// 半模态编辑页Column公共样式（含非通用公共属性采用Extend继承的方式抽取）
@Extend(Column)
function EditColumn() {
  .padding({ left: 12, right: 12 })
  .width('100%')
  .margin({ bottom: 10 })
  .borderRadius(BORDER_RADIUS_20)
  .backgroundColor($r('app.color.container_background'))
  .justifyContent(FlexAlign.SpaceEvenly) // 非通用公共属性
}

// 半模态编辑页Row公共样式（含非通用公共属性采用Extend继承的方式抽取）
@Extend(Row)
function EditRow() {
  .width('100%')
  .justifyContent(FlexAlign.SpaceBetween) // 非通用公共属性
}

// 半模态编辑页Text共同属性（Text独有属性采用Extend继承的方式抽取）
@Extend(Text)
function EditText() {
  .font({ size: 16 })
  .fontColor($r('sys.color.font_primary')) // 一级文本色，黑色
}

// 半模态编辑页标题
@Component
struct EditTitle {
  @State title: ResourceStr = $r('app.string.Packet_mode')
  build() {
    Text(this.title)
      .width('100%')
      .fontSize(16)
      .fontColor($r('sys.color.font_secondary'))
      .textAlign(0)
      .margin({ bottom: 10 })
  }
}
