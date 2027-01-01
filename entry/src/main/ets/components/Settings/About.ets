import { AboutListItemProp, BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
  moreData,
  ListMoreData,
  getAboutList,
  TCItemProp,
  FAQList,
  ThirdServicesList,
  UseGuidanceList,
  LinkList,
  CollaboratorsList,
  CollaboratorsListItemProp,
} from "../../common/entity/Constants"
import TopBuilder from "./TopBuilder"
import { Xb_Studio, Xb_ToastUtil,} from "xb_components"
import { hilog } from "@kit.PerformanceAnalysisKit"
import { LengthMetrics, PromptAction, SymbolGlyphModifier } from "@kit.ArkUI"
import { AppConfig, AppState, ClashCore, isEnd, UIConfig } from "../../entryability/AppState"
import { ClashConfig } from "proxy_core"
import ClashViewModel from "../../entryability/ClashViewModel"
import { common } from "@kit.AbilityKit"
import AppReleaseUpdateService, {
  APP_RELEASES_URL,
  APP_REPOSITORY_URL,
  AppReleaseInfo,
  ReleaseDownloadProgress,
  ReleaseDownloadResult,
  ReleaseDownloadStats,
  ReleaseDownloadTask
} from "../../common/utils/AppReleaseUpdateService"
import {
  formatByteSize,
  formatDownloadCount,
  formatDownloadSpeed
} from "../../common/utils/ReleaseUpdateHelpers"
import { shareFileByPath } from "../../common/utils/SystemShareUtil"
import { customAnimationUtil } from "../../common/utils/Animation"
import { removeItemsByIndex } from "../../common/utils/RemoveItemsUtils"
import { customVibrator } from "../../common/utils/VibratorUtil"
import { customSound } from "../../common/utils/SoundPoolUtil"
import { getResourceString } from "../../common/utils/ResourceStringUtil"
import { extractUpdateInfo, getUpdateInfo, UpdateInfo } from "../../common/utils/CheckUpdateUtil"
import { PageMargin } from "../../common/breakpoint/BreakPoint"
import { icon_primary } from '../Common/Common'
import { Xb_GoToWeb, Xb_HandleMailto } from "xb_components/src/main/ets/utils/JumpTo"
import { Xb_Copy } from "xb_components/src/main/ets/utils/ClipBoardUtil"
import { openQuickFeedback } from "../../common/utils/FeedbackService"
import { UpdateLogData } from "../Start/UpdateLog"

@Component
struct About {

  // 主题色
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @State aboutList: AboutListItemProp[] = []
  // 更多页列表数组
  @Consume moreList: moreData[]
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('clashConfig') clashConfig: ClashConfig = new ClashConfig()
  @StorageLink ('isLandscapePhone') isLandscapePhone: boolean = false
  @State downloadStats: ReleaseDownloadStats | null = null
  // 点击次数
  @State clickCount: number = 0
  // 实验功能开关列表行数据
  @Consume ExperimentData: AboutListItemProp
  @Consume theAppVersionInfo: UpdateInfo

  onClickCount() {
    // 振动触发
    if (this.uiConfig.isVibrate) {
      customVibrator.vibratorTriggerOfHapticClockTimer()
    }
    hilog.info(0xFF00, "AboutClickTag", "点击次数: %{public}d", this.clickCount)
    if(this.uiConfig.enabledADvanced) {
      Xb_ToastUtil.showToast({message: '已处于高级模式' /*$r('app.string.click_prompt')*/, duration: 2000 })
    } else {
      if (this.clickCount >= 5) {
        this.uiConfig.enabledADvanced = true
        this.uiConfig.isShowExperimentalFunction = true
        // 刷新关于页面数据
        this.aboutList.splice(1, 0, this.ExperimentData)
        // 刷新更多页面数据
        this.moreList = ListMoreData()
        Xb_ToastUtil.showToast({message: '高级模式已开启' /*$r('app.string.click_prompt')*/, duration: 2000 })
        //音效触发
        customSound.playAudioForSoundPool()
      } else if (this.clickCount === 3) {
        Xb_ToastUtil.showToast({message: '什么东西闪过去了' /*$r('app.string.click_prompt')*/, duration: 1000 })
      }
    }
  }

  // 列表行跳转处理
  handleCheck(name?: string) {
    switch (name) {
      case 'Update':
        // 检查更新
        hilog.info(0xFF00, "AboutestTag", "检查更新")
      break
      case 'Telegram':
      case 'Discord':
      case 'Email':
        Xb_GoToWeb('https://github.com/ykandbl/ClashBox-Enhanced/issues')
      break
      case 'Repositories':
        Xb_GoToWeb('https://github.com/ykandbl/ClashBox-Enhanced')
      break
      default:
        this.SettingsPageInfos.pushPathByName(name, false)
    }
  }

  // 列表行开关事件处理
  handleToggle(isOn: boolean, name: string) {
    switch (name) {
      case 'ExperimentalFunction':
        // 实验功能开关
        // 持久化实验功能开关状态
        this.uiConfig.isShowExperimentalFunction = isOn
        hilog.info(0xFF00, "AboutestTag", "实验功能")
        if(isOn) {
          this.uiConfig.isShowExperimentalFunction = true
          // 显示分流策略
          this.moreList = ListMoreData()
        } else {
          this.uiConfig.isShowExperimentalFunction = false
          // 屏蔽分流策略
          // this.moreList = removeItemsByIndex(this.moreList, [5])
        }
        break
      case 'Auto':
      // 自动检查更新
      hilog.info(0xFF00, "AboutestTag", "自动检查更新")
      this.uiConfig.autoCheckUpdate = isOn
    }
  }

  // 刷新实验功能启用开关状态
  refreshShowExperimentalFunction(isOn: boolean) {
    const showItem = this.aboutList[1]
    if (showItem && showItem.children) {
      showItem.children[0].isOn = isOn
      // 使用splice来更新父组件数组
      this.aboutList.splice(1, 1, showItem)
    }
  }
  // 刷新内核版本信息显示
  refreshShowKernelVersion(kernel?: ClashCore) {
    hilog.info(0xFF00, "SettingsKerneltestTag", "当前显示内核：%{public}d", this.appConfig.clashCore)
    const showItem = this.aboutList[0]
    if (showItem && showItem.children) {
      switch (kernel) {
        case 0:
          showItem.children[1].subtitle = `mihomo ${showItem.children[1].subtitle}`
          break
        case 1:
          showItem.children[1].subtitle = `稳定模式 ${showItem.children[1].subtitle}`
          break
        case 2:
          showItem.children[1].subtitle = `ClashRS ${showItem.children[1].subtitle}`
          break
      }
      // 使用splice来更新父组件数组
      this.aboutList.splice(0, 1, showItem)
    }
  }

  aboutToAppear(): void {
    this.aboutList = getAboutList()
    // 音效
    customSound.initSoundPool(3, 'di.mp3')
    // 页面加载时初始化实验功能启用状态
    this.refreshShowExperimentalFunction(this.uiConfig.isShowExperimentalFunction)
    // 加载时初始化内核版本显示
    this.refreshShowKernelVersion(this.appConfig.clashCore)
    hilog.info(0xFF00, "AboutClickTag", "高级功能: %{public}s", this.uiConfig.enabledADvanced)
    if (this.uiConfig.enabledADvanced === false && this.aboutList.length === 6) {
      this.aboutList = removeItemsByIndex(this.aboutList, [1])
    }
    const mixedPort = Number(this.clashConfig['mixed-port'] ?? 7890)
    void AppReleaseUpdateService.fetchTotalDownloadStats(
      ClashViewModel.vpnStarted,
      mixedPort,
      AppState.versionName
    ).then((stats: ReleaseDownloadStats | null): void => {
      if (stats) {
        this.downloadStats = stats
      }
    })
  }

  aboutToDisappear(): void {
    customSound.destroySoundPool()
  }

  build() {
    NavDestination() {
      // 标题
      TopBuilder({
        title: $r('app.string.About'),
        })
      // List主体
      List() {
        // Logo&名称
        ListItem() {
          Column({space: 15}) {
            // logo
            Stack() {
              Image($r('app.media.background_white_large'))
                .borderRadius(25)
                .height(106)
                .zIndex(1)
              Image($r("app.media.foreground_box_cat_large"))
                .height(106)
                .zIndex(2)
            }
            // 名称
            Image($r("app.media.clash_box_blue"))
              .width(192)
            Row({ space: 8 }) {
              if (this.downloadStats && this.downloadStats.displayText.length > 0) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.arrowshape_down_to_line_fill'))
                    .fontSize(13)
                    .fontColor([this.icon_emphasize])
                  Text(`累计下载 ${this.downloadStats.displayText}`)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_secondary'))
                }
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .borderRadius(15)
                .backgroundColor($r('app.color.container_background'))
              }
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.star_fill'))
                  .fontSize(13)
                  .fontColor([this.icon_emphasize])
                Text('GitHub · Star')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.icon_emphasize)
              }
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(15)
              .backgroundColor($r('app.color.container_background'))
              .onClick(() => {
                Xb_GoToWeb(APP_REPOSITORY_URL)
              })
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
                  .fontSize(13)
                  .fontColor([this.icon_emphasize])
                Text('反馈问题')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.icon_emphasize)
              }
              .padding({ left: 11, right: 11, top: 6, bottom: 6 })
              .borderRadius(15)
              .backgroundColor($r('app.color.container_background'))
              .onClick(() => {
                void openQuickFeedback()
              })
            }
            .justifyContent(FlexAlign.Center)
            Text('由 ykandbl 免费开源维护 · 官方仅发布于 GitHub，谨防付费倒卖')
              .fontSize(11.5)
              .fontColor($r('sys.color.font_tertiary'))
              .textAlign(TextAlign.Center)
          }
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .width('100%')
         // .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)
          .padding({ top: 18, bottom: 16 })
        }
        .margin({bottom: 10 })
           .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))

        ForEach(this.aboutList, (item: AboutListItemProp, index: number) => {
          ListItem() {
            Column() {
              ForEach(item.children, (itemChild: AboutListItemProp, i: number) => {
                if (itemChild.children) {
                  // 存在子项
                  Column() {
                    Row() {
                      Text(itemChild.title)
                        .height(53)
                        .fontWeight(FontWeight.Medium)
                        .padding({ left: 12 })
                        .fontSize(16)
                      Blank()
                      Row() {
                        Text(itemChild.subtitle)
                          .fontWeight(FontWeight.Normal)
                          .fontSize(14)
                          .margin({right: 5})
                        SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill'))
                          .fontSize(14)
                          .fontColor([icon_primary])
                          .margin({left: 7})
                      }.margin({right: 20})
                    }.width('100%')
                    // 分割线
                    if(!isEnd(item.children!.length,i))
                      Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')

                  }
                     .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
                  .onClick(() => {
                    // 这里什么都没有
                  })
                } else { // 无子项
                  Column() {
                    Row() {
                      Column() {
                        Text(itemChild.title)
                          .fontWeight(FontWeight.Medium)
                          .fontSize(16)
                        if(itemChild.subtitle && itemChild.sign === 1) {
                          Text(itemChild.subtitle)
                            .fontWeight(FontWeight.Normal)
                            .fontSize(14)
                            .margin({top: 2})
                        }
                      }
                      .height(53)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(HorizontalAlign.Start)
                      .margin({ left: 12 })
                      Blank()
                      if(itemChild.sign === 1) {
                        // 开关型
                        Toggle({ type: ToggleType.Switch, isOn: itemChild.isOn })
                          .selectedColor(this.icon_emphasize)
                          .margin({right: 12})
                          .onChange((isOn: boolean) => {
                            // 进入开关事件处理
                            this.handleToggle(isOn, itemChild.name)
                          })
                      } else if(itemChild.sign === 2) {
                        // 跳转型
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(28)
                          .margin({right: 12})
                          .fontColor([icon_primary])
                      } else if(itemChild.sign === 0) {
                        // 普通型
                        Text(itemChild.subtitle)
                          .fontWeight(FontWeight.Normal)
                          .fontSize(14)
                          .margin({right: 12})
                          .hitTestBehavior(HitTestMode.None)
                      }
                    }.width('100%')
                    // 分割线
                   if(!isEnd(item.children!.length,i))
                     Row().height(0.5).backgroundColor($r('app.color.divider')).width('93%')

                  }
                  .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
                  .onClick(() => {
                   if(itemChild.sign === 1) {
                     // 点击提示 防误触
                     Xb_ToastUtil.showToast({message: $r('app.string.click_prompt'), duration: 2000 })
                      if (itemChild.name === 'ExperimentalFunction') {

                      // } else {
                      //   // 改变自动检查更新开关状态 显式动画
                      //   this.getUIContext()?.animateTo({
                      //     duration: this.uiConfig.animationSpeed,
                      //     curve: Curve.Ease
                      //   }, () => {
                      //     const childItem = this.aboutList[4]
                      //     if (childItem && childItem.children) {
                      //       childItem.children[2].isOn = !childItem.children[2].isOn
                      //       // 使用splice来更新父组件数组
                      //       this.aboutList.splice(4, 1, childItem)
                      //     }
                      //   })
                      }

                    } else if (itemChild.sign === 2) {
                      // 进入列表行跳转处理
                      this.handleCheck(itemChild.name)
                    } else if (itemChild.sign === 0) {
                     if (itemChild.name === 'ApplicationVersion') {
                       hilog.info(0xFF00, "AboutClickTag", "前: %{public}d", this.clickCount)
                       // TODO 高级模式
                       // this.clickCount++
                       // this.onClickCount()
                       hilog.info(0xFF00, "AboutClickTag", "后: %{public}d", this.clickCount)
                     }
                   }
                  })
                }
              }, (itemChild: AboutListItemProp) => itemChild.name )
            }
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
            .margin({bottom: 10 })
          }

        })
      }
      .width('100%')
      .alignListItem(ListItemAlign.Center)
      .contentEndOffset(CONTENT_END_OFFSET_150 - 85)
      .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
    }
    .width('100%')
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.clear()
      return true
    })
  }
}
export default About

/**
 * 小白工坊
 */
@Component
export struct AboutXBStudio {
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack

  build() {
    NavDestination() {
      TopBuilder({
        title: $r('app.string.About'), 
        subtitle: $r('app.string.xb_studio'), 
        })
      // 小白工坊
      Xb_Studio({
        route: undefined /*UIUtils.enableV2Compatibility(this.SettingsPageInfos)*/,
        showTopTitle: false,
        PageBackgroundColor: $r('app.color.background'),
        ItemBackgroundColor: $r('app.color.container_background')
      })
    }
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }

}

/**
 *  协作者名单页面
 */
@Component
export struct AboutCollaborators {
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @State CollaboratorsList: CollaboratorsListItemProp[] = CollaboratorsList
  private promptAction: PromptAction = this.getUIContext().getPromptAction()
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1

  build() {
    NavDestination() {
      TopBuilder({
        title: $r('app.string.About'),
        subtitle: $r('app.string.collaborators'),
        })
      List() {
        ForEach(this.CollaboratorsList, (item: CollaboratorsListItemProp, index: number) => {
          ListItem() {
            Column() {
              Row() {
                // 头像
                Image(item.image)
                  .width(48)
                  .height(48)
                  .borderRadius(100)
                  .interpolation(ImageInterpolation.High)
                  .transition(customAnimationUtil.isScaleTranIcon(10,this.uiConfig))
                Column() {
                  // 名字
                  Text(item.title)
                    .fontSize(20)
                    .fontWeight(FontWeight.Bold)
                  Text(item.subtitle)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .maxLines(1)
                    .fontSize(16)
                    .fontWeight(FontWeight.Normal)
                    .margin({top: 2})
                }
                .alignItems(HorizontalAlign.Start)
                .margin({left: 16})
              }
              .width('100%')
              .justifyContent(FlexAlign.Start)

              if(item.contact) {
                Row() {
                  Button(item.contact, { type: ButtonType.Capsule, stateEffect: true })
                    .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
                    .backgroundColor($r('app.color.button_container_background'))
                    .fontColor(this.icon_emphasize)
                    .width(90)
                    .height(26)
                    .onClick(() => {
                      if (item.sign == 0) {
                        Xb_GoToWeb(item.link)
                      } else if (item.sign == 1) {
                        Xb_HandleMailto(item.link)
                      } else if (item.sign == 2) {
                        Xb_Copy(item.link)
                        Xb_ToastUtil.showToast({ message: `${getResourceString($r('app.string.qq_copy'), this)}：${item.link}`})
                      }
                    })
                  if(item.contact2) {
                    Button(item.contact2, { type: ButtonType.Capsule, stateEffect: true })
                           .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
                      .backgroundColor($r('app.color.button_container_background'))
                      .fontColor(this.icon_emphasize)
                      .margin({left: 6})
                      .width(90)
                      .height(26)
                      .onClick(() => {
                        // 柯蓝KL Telegram
                        Xb_GoToWeb('https://xxxx')
                      })
                  }
                }
                .margin({top: 12})
                .width('100%')
                .justifyContent(FlexAlign.Start)
              }
            }
          }
          .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)
          .margin({bottom: 10 })
          .width('100%')
          .padding({left: 12, top: 12, bottom: 12})
        })
      }
      .width('100%')
      .alignListItem(ListItemAlign.Center)
      .contentEndOffset(CONTENT_END_OFFSET_150 - 85)
      .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
    }.width('100%')
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

/**
 * 版本历史页面：明确区分自维护版本与原作者仓库历史。
 */
@Component
export struct AboutUpdateHistory {
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1

  @Builder
  historyEntry(item: TCItemProp) {
    Column() {
      Text(item.title)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .width('100%')
      Text(item.content)
        .fontSize(15)
        .lineHeight(24)
        .margin({ top: 8 })
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 14 })
    .backgroundColor($r('app.color.container_background'))
    .borderRadius(BORDER_RADIUS_20)
  }

  build() {
    NavDestination() {
      Column() {
        TopBuilder({
          title: $r('app.string.version_history'),
        })
        List({ space: 10 }) {
          ListItem() {
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text('免费开源维护 · ykandbl')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text('官方仅发布于 GitHub，谨防付费倒卖')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button({ type: ButtonType.Capsule }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.star_fill'))
                    .fontSize(13)
                    .fontColor([Color.White])
                  Text('点个 Star')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                }
                .padding({ left: 12, right: 12 })
              }
              .height(34)
              .backgroundColor(this.icon_emphasize)
              .onClick(() => {
                Xb_GoToWeb(APP_REPOSITORY_URL)
              })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
          }
          ListItem() {
            Text($r('app.string.self_maintained_history'))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor('#2D7FF9')
              .width('100%')
              .padding({ left: 14, top: 8, bottom: 2 })
          }
          ForEach(UpdateLogData.filter((item: TCItemProp) => !String(item.title).startsWith('1.')), (item: TCItemProp) => {
            ListItem() {
              this.historyEntry(item)
            }
          }, (item: TCItemProp) => `${item.title}`)
          ListItem() {
            Text($r('app.string.upstream_history'))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .width('100%')
              .padding({ left: 14, top: 12, bottom: 2 })
          }
          ForEach(UpdateLogData.filter((item: TCItemProp) => String(item.title).startsWith('1.')), (item: TCItemProp) => {
            ListItem() {
              this.historyEntry(item)
            }
          }, (item: TCItemProp) => `${item.title}`)
        }
        .width('100%')
        .contentEndOffset(CONTENT_END_OFFSET_150 - 85)
        .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
      }
      .width('100%')
      .height('100%')
    }
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

/**
 *  三方库与服务
 */
@Component
export struct ThirdServices {
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @State thirdServicesList: TCItemProp[] = ThirdServicesList
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()


  build() {
    NavDestination() {
      TopBuilder({
          title: $r('app.string.About'), 
          subtitle: $r('app.string.third_party_services'), 
        })
      List({space: 10}) {
        ForEach(this.thirdServicesList, (item: TCItemProp, index: number) => {
          ListItem() {
            Column() {
              // 项目
              Text(`${getResourceString($r('app.string.Name'), this)}: ${item.title}`)
                .fontSize(17)
                .fontWeight(FontWeight.Medium)
              // 内容
              Text(`${getResourceString($r('app.string.project'), this)}: ${item.content}`)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .maxLines(1)
                .fontSize(17)
                .fontWeight(FontWeight.Normal)
                .margin({top: 2})
            }.width('100%')
            .margin({left: 12})
            .alignItems(HorizontalAlign.Start)
          }
          .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)
          .width('100%')
          .padding({left: 12, top: 12, bottom: 12})
          .onClick(() => {
            Xb_GoToWeb(getResourceString(item.content, this))
          })
        }, (item: TCItemProp) => getResourceString(item.title, this))
      }
      .width('100%')
      .alignListItem(ListItemAlign.Center)
      .contentEndOffset(CONTENT_END_OFFSET_150 - 65)
      .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
    }.width('100%')
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

/**
 *  使用引导
 */
@Component
export struct UseGuidance {
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @State useGuidanceList: TCItemProp[] = UseGuidanceList
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()


  build() {
    NavDestination() {
      TopBuilder({
        title: $r('app.string.About'),
        subtitle: $r('app.string.UseGuidance'),
        })
      List({space: 10}) {
        ForEach(this.useGuidanceList, (item: TCItemProp, index: number) => {
          ListItem() {
            Column() {
              // 项目
              Row() {
                Text('·')
                  .fontSize(32)
                  .fontWeight(FontWeight.Bolder)
                Text() {
                  Span(item.title)
                    .fontSize(17)
                    .fontWeight(FontWeight.Medium)
                }
              }.alignItems(VerticalAlign.Center)
              // 内容
              Image(item.content)
                .height(169)
                .width('100%')
                .borderRadius(BORDER_RADIUS_20)
            }.width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)
          .width('100%')
          .padding(12)
        }, (item: TCItemProp) => getResourceString(item.title, this))
      }
      .width('100%')
      .alignListItem(ListItemAlign.Center)
      .contentEndOffset(CONTENT_END_OFFSET_150 - 65)
      .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
    }.width('100%')
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

/**
 *  常见问题
 */
@Component
export struct FAQ {
  @State FAQlist: TCItemProp[] = FAQList
  @State linkList: TCItemProp[] = LinkList
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1

  build() {
    NavDestination() {
      TopBuilder({
          title: $r('app.string.About'), 
          subtitle: $r('app.string.FAQ'), 
        })
      List({space: 10}) {
        ListItem() {
          Row({space: 10}) {
            SymbolGlyph($r('sys.symbol.info_circle'))
              .fontSize(24)
              //.margin({left: 7})
              .fontColor([icon_primary])
            Flex({
              alignContent: FlexAlign.Start,
              direction: FlexDirection.Row,
              wrap: FlexWrap.Wrap,
            }) {
              Text() {
                Span($r('app.string.statement'))
                Span($r('app.string.third_party_services'))
                  .fontColor(this.icon_emphasize)
                  .onClick(() => {
                    this.SettingsPageInfos.pushPathByName('Three', false)
                  })
                Span($r('app.string.statement_1'))
              }.textAlign(TextAlign.JUSTIFY)
            }.width('88%')
          }.width('100%')
          .justifyContent(FlexAlign.Start)
        }.width('100%')
        .margin({top: 5})

        ListItem() {
          Flex({
            alignContent: FlexAlign.Start,
            direction: FlexDirection.Row,
            wrap: FlexWrap.Wrap,
          }) {
            Text($r('app.string.qa_tips'))
              .textAlign(TextAlign.JUSTIFY)
              .margin({top: 5, bottom: 5})
          }//.margin({left: 11})
        }

        ListItem() {
          Column(){
            Text('F&Q')
              .fontSize(16)
          }.width('100%')
          //.margin({left: 11})
          .alignItems(HorizontalAlign.Start)
        }.width('100%')
        // F&Q
        ForEach(this.FAQlist, (item: TCItemProp) => {
          ListItem() {
            Flex({
              direction: FlexDirection.Column,
              space: { main: LengthMetrics.vp(3)}
            }) {
              Flex({
                direction: FlexDirection.Row,
                space: { main: LengthMetrics.vp(3)},
                alignItems: ItemAlign.Center
              }) {
                Text('·')
                  .fontSize(32)
                  .fontWeight(FontWeight.Bolder)
                  .textIndent(2)
                Text(item.title)
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                 // .copyOption(CopyOptions.LocalDevice)
              }.width('96%')//.margin({left: 8})
              Text(item.content)
                .fontSize(15)
               // .margin({left: 11})
                .fontWeight(FontWeight.Regular)
                .copyOption(CopyOptions.LocalDevice)
                .textAlign(TextAlign.JUSTIFY)
            }.width('100%')
          }
        }, (item: TCItemProp) => getResourceString(item.title, this))
        // 附录
        ListItem() {
         Column({space: 3}) {
           Text($r('app.string.attach'))
             .fontSize(15)
             .fontWeight(FontWeight.Regular)
           // 转换链接
           ForEach(this.linkList, (item: TCItemProp, index: number) => {
             Row() {
               Text(`${getResourceString($r('app.string.link'), this)}${index + 1}：`)
                 .fontSize(15)
                 .fontWeight(FontWeight.Regular)
               Text(item.title)
                 .fontSize(15)
                 .fontColor(this.icon_emphasize)
                 .fontWeight(FontWeight.Regular)
                 .copyOption(CopyOptions.LocalDevice)
                 .decoration({
                   type: TextDecorationType.Underline,
                   color: this.icon_emphasize
                 })
                 .onClick(() => {
                   Xb_GoToWeb(item.content as string)
                 })
             }.width('100%')
           }, (item: TCItemProp) => getResourceString(item.title, this))

         }//.margin({left: 11})
          .alignItems(HorizontalAlign.Start)
        }.width('100%')

      }.width('100%')
      .contentEndOffset(85)
      .alignListItem(ListItemAlign.Center)
      .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
    }.width('100%')
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}

/**
 *  检查更新页
 */
@Component
export struct CheckUpdate {
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('clashConfig') clashConfig: ClashConfig = new ClashConfig()
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @Consume theAppVersionInfo: UpdateInfo

  @State checking: boolean = false
  @State checkError: string = ''
  @State releaseInfo: AppReleaseInfo = AppReleaseUpdateService.emptyInfo(AppState.versionName)
  @State downloadStats: ReleaseDownloadStats | null = null
  @State autoCheckEnabled: boolean = true
  @State ignoredVersion: string = ''
  @State downloading: boolean = false
  @State downloadPercent: number = 0
  @State downloadedBytes: number = 0
  @State totalBytes: number = 0
  @State speedBytesPerSec: number = 0
  @State downloadResult: ReleaseDownloadResult | null = null
  @State downloadError: string = ''
  private downloadTask: ReleaseDownloadTask | null = null

  aboutToAppear(): void {
    void this.loadUpdatePrefs()
    void this.checkUpdate(false)
  }

  private async loadUpdatePrefs(): Promise<void> {
    this.autoCheckEnabled = await AppReleaseUpdateService.isAutoCheckEnabled()
    this.ignoredVersion = await AppReleaseUpdateService.getIgnoredVersion()
  }

  aboutToDisappear(): void {
    this.downloadTask?.cancel()
    this.downloadTask = null
  }

  async checkUpdate(forceStatsRefresh: boolean = false): Promise<void> {
    if (this.checking) return
    this.checking = true
    this.checkError = ''
    const mixedPort = Number(this.clashConfig['mixed-port'] ?? 7890)
    const statsPromise = AppReleaseUpdateService.fetchTotalDownloadStats(
      ClashViewModel.vpnStarted,
      mixedPort,
      AppState.versionName,
      forceStatsRefresh
    )
    try {
      const info = await AppReleaseUpdateService.checkManually(
        ClashViewModel.vpnStarted,
        mixedPort,
        AppState.versionName
      )
      this.releaseInfo = info
      this.theAppVersionInfo = {
        tag_name: info.latestVersion,
        name: info.name,
        published_at: info.publishedAt,
        browser_download_url: info.downloadUrl,
        body: info.body
      }
    } catch (err) {
      const reason = (err as Error).message || '检查更新失败，请确认网络或代理连接'
      this.checkError = reason
      hilog.warn(0xC042, 'CheckUpdate', `检查更新失败: ${reason}`)
    } finally {
      try {
        const stats = await statsPromise
        if (stats) {
          this.downloadStats = stats
        }
      } catch (_) {}
      this.checking = false
    }
  }

  private startDownload(): void {
    if (this.downloading || !this.releaseInfo.downloadUrl) return
    const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!hostContext) return
    this.downloading = true
    this.downloadError = ''
    this.downloadResult = null
    this.downloadPercent = 0
    this.downloadedBytes = 0
    this.totalBytes = this.releaseInfo.assetSize
    this.speedBytesPerSec = 0
    const mixedPort = Number(this.clashConfig['mixed-port'] ?? 7890)
    const task = AppReleaseUpdateService.startDownload(
      hostContext,
      this.releaseInfo,
      ClashViewModel.vpnStarted,
      mixedPort,
      (progress: ReleaseDownloadProgress): void => {
        this.downloadedBytes = progress.downloadedBytes
        this.totalBytes = progress.totalBytes
        this.speedBytesPerSec = progress.speedBytesPerSec
        this.downloadPercent = progress.percent
      }
    )
    this.downloadTask = task
    task.promise.then((result: ReleaseDownloadResult): void => {
      this.downloadResult = result
      this.downloading = false
      this.downloadTask = null
      this.downloadPercent = 100
      Xb_ToastUtil.showToast({
        message: result.sha256Verified ? '下载完成，SHA-256 校验通过' : '安装包已保存到下载目录',
        duration: 2500
      })
    }).catch((err: Error): void => {
      this.downloading = false
      this.downloadTask = null
      this.downloadError = err.message || '下载失败，请重试'
    })
  }

  private sharePackage(): void {
    if (!this.downloadResult) return
    const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!hostContext) return
    shareFileByPath(hostContext, this.downloadResult.savedPath, this.downloadResult.fileName)
  }

  build() {
    NavDestination() {
      TopBuilder({
        title: $r('app.string.Check_Updates'),
      })
      List({ space: 12 }) {
        // 1. 版本信息与检查状态卡片
        ListItem() {
          Column({ space: 10 }) {
            Row() {
              Column({ space: 4 }) {
                Row({ space: 8 }) {
                  Text(this.releaseInfo.latestVersion
                    ? (this.releaseInfo.isNewer ? '发现新版本' : '已是最新版本')
                    : (this.checking ? '正在检查更新…' : '等待检查'))
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('sys.color.font_primary'))
                  if (this.releaseInfo.latestVersion) {
                    Text(this.releaseInfo.latestVersion)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Color.White)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(9)
                      .backgroundColor(this.releaseInfo.isNewer ? this.icon_emphasize : '#20A464')
                  }
                }
                Text(`当前安装版本：v${AppState.versionName}` +
                  (this.releaseInfo.publishedAt ? ` · 发布于 ${this.releaseInfo.publishedAt.split('T')[0]}` : ''))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                if (this.downloadStats && this.downloadStats.displayText.length > 0) {
                  Text(
                    `全版本累计下载：${this.downloadStats.displayText} 次` +
                    (this.downloadStats.latestReleaseDownloads > 0
                      ? ` · 本版 ${formatDownloadCount(this.downloadStats.latestReleaseDownloads)} 次`
                      : '')
                  )
                    .fontSize(12)
                    .fontColor(this.icon_emphasize)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button({ type: ButtonType.Circle }) {
                if (this.checking) {
                  LoadingProgress().width(18).height(18).color(this.icon_emphasize)
                } else {
                  SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                    .fontSize(20)
                    .fontColor([this.icon_emphasize])
                }
              }
              .width(36)
              .height(36)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .enabled(!this.checking && !this.downloading)
              .onClick(() => {
                void this.checkUpdate(true)
              })
            }
            .width('100%')

            if (this.checkError.length > 0) {
              Text(this.checkError)
                .fontSize(13)
                .fontColor('#E84040')
                .width('100%')
            }

            if (this.releaseInfo.assetName.length > 0) {
              Row() {
                Text(this.releaseInfo.assetName)
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                if (this.releaseInfo.assetSize > 0) {
                  Text(formatByteSize(this.releaseInfo.assetSize))
                    .fontSize(12)
                    .fontColor(this.icon_emphasize)
                    .margin({ left: 8 })
                }
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .borderRadius(10)
              .backgroundColor($r('app.color.settings_container_background'))
            }
          }
          .width('100%')
          .padding(16)
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(BORDER_RADIUS_20)

        // 1.5 自动检查更新开关
        ListItem() {
          Row({ space: 12 }) {
            Column({ space: 3 }) {
              Text('启动代理后自动检查更新')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text('关闭后不再自动弹窗提醒，可随时在本页手动检查')
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.autoCheckEnabled })
              .selectedColor(this.icon_emphasize)
              .onChange((isOn: boolean) => {
                this.autoCheckEnabled = isOn
                void AppReleaseUpdateService.setAutoCheckEnabled(isOn)
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        }
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(BORDER_RADIUS_20)

        // 2. 应用内一键下载与操作卡片
        if (this.releaseInfo.latestVersion.length > 0) {
          ListItem() {
            Column({ space: 10 }) {
              Text('鸿蒙侧载安装包需使用个人签名工具签名后安装；支持在应用内直接下载到系统「下载」目录并自动校验 SHA-256。')
                .fontSize(13)
                .lineHeight(19)
                .fontColor($r('sys.color.font_secondary'))
                .width('100%')

              if (this.downloading) {
                Column({ space: 6 }) {
                  Progress({ value: this.downloadPercent, total: 100, type: ProgressType.Linear })
                    .width('100%')
                    .color(this.icon_emphasize)
                  Row() {
                    Text(`${formatByteSize(this.downloadedBytes)} / ${formatByteSize(this.totalBytes)}`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                    Blank()
                    Text(`${formatDownloadSpeed(this.speedBytesPerSec)} · ${this.downloadPercent}%`)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.icon_emphasize)
                  }
                  .width('100%')
                  Button('取消下载')
                    .width('100%')
                    .fontColor('#E84040')
                    .backgroundColor($r('app.color.settings_container_background'))
                    .onClick(() => {
                      this.downloadTask?.cancel()
                    })
                }
                .width('100%')
              } else {
                if (this.downloadResult) {
                  Column({ space: 4 }) {
                    Text(this.downloadResult.sha256Verified
                      ? '已保存到系统「下载」目录 · SHA-256 校验通过'
                      : '已保存到系统「下载」目录')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#20A464')
                      .width('100%')
                    Text(`文件：Download/org.xbgroup.clashboxLTS/${this.downloadResult.fileName}`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                      .width('100%')
                  }
                  .width('100%')
                  .padding(10)
                  .borderRadius(12)
                  .backgroundColor('#1420A464')

                  Row({ space: 10 }) {
                    Button('分享安装包')
                      .layoutWeight(1)
                      .fontColor(Color.White)
                      .backgroundColor(this.icon_emphasize)
                      .onClick(() => this.sharePackage())
                    Button('重新下载')
                      .fontColor($r('sys.color.font_primary'))
                      .backgroundColor($r('app.color.settings_container_background'))
                      .onClick(() => this.startDownload())
                  }
                  .width('100%')
                } else {
                  if (this.downloadError.length > 0) {
                    Text(this.downloadError)
                      .fontSize(13)
                      .fontColor('#E84040')
                      .width('100%')
                  }
                  if (this.releaseInfo.downloadUrl.length > 0) {
                    Button(this.releaseInfo.assetSize > 0
                      ? `一键下载未签名 HAP（${formatByteSize(this.releaseInfo.assetSize)}）`
                      : '一键下载未签名 HAP')
                      .width('100%')
                      .fontColor(Color.White)
                      .backgroundColor(this.icon_emphasize)
                      .onClick(() => this.startDownload())
                  }
                }

                Row({ space: 10 }) {
                  Button('打开 Release 网页')
                    .layoutWeight(1)
                    .fontColor(this.icon_emphasize)
                    .backgroundColor($r('app.color.settings_container_background'))
                    .onClick(() => {
                      Xb_GoToWeb(this.releaseInfo.releaseUrl || APP_RELEASES_URL)
                    })
                  if (this.releaseInfo.isNewer) {
                    if (this.ignoredVersion === this.releaseInfo.latestVersion) {
                      Button('恢复提醒')
                        .fontColor(this.icon_emphasize)
                        .backgroundColor($r('app.color.settings_container_background'))
                        .onClick(async () => {
                          await AppReleaseUpdateService.clearIgnoredVersion()
                          this.ignoredVersion = ''
                          Xb_ToastUtil.showToast({
                            message: `已恢复 ${this.releaseInfo.latestVersion} 更新提醒`,
                            duration: 2000
                          })
                        })
                    } else {
                      Button('跳过此版本')
                        .fontColor($r('sys.color.font_secondary'))
                        .backgroundColor($r('app.color.settings_container_background'))
                        .onClick(async () => {
                          await AppReleaseUpdateService.ignoreVersion(this.releaseInfo.latestVersion)
                          this.ignoredVersion = this.releaseInfo.latestVersion
                          Xb_ToastUtil.showToast({
                            message: `已跳过 ${this.releaseInfo.latestVersion}，后续不再弹窗提醒`,
                            duration: 2000
                          })
                        })
                    }
                  }
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(16)
          }
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)
        }

        // 3. Release 完整更新内容卡片
        if ((this.releaseInfo.formattedBody || this.releaseInfo.body).length > 0) {
          ListItem() {
            Column({ space: 8 }) {
              Text(`Release 更新说明 · ${this.releaseInfo.name || this.releaseInfo.latestVersion}`)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('sys.color.font_primary'))
                .width('100%')
              Text(this.releaseInfo.formattedBody || this.releaseInfo.body)
                .fontSize(13.5)
                .lineHeight(21)
                .fontColor($r('sys.color.font_primary'))
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }
            .width('100%')
            .padding(16)
          }
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)
        }

        ListItem() {
          Text() {
            Span('所有自维护更新均发布于 ')
            Span('GitHub Releases')
              .fontColor(this.icon_emphasize)
              .onClick(() => {
                Xb_GoToWeb(APP_RELEASES_URL)
              })
            Span('（https://github.com/ykandbl/ClashBox-Enhanced）。')
          }
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
          .padding({ left: 8, right: 8, bottom: 24 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
    }
    .width('100%')
    .backgroundColor($r('app.color.background'))
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.SettingsPageInfos.pop(true)
      return true
    })
  }
}
