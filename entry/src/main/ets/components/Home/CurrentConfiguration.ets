import { BreakpointState } from "../../common/breakpoint/breakpointsystem"
import { CardTitle } from "./CardTitleBuilder"
import { PromptAction } from "@kit.ArkUI"
import { AppConfig, UIConfig } from "../../entryability/AppState"
import { customVibrator } from "../../common/utils/VibratorUtil"
import ClashViewModel from "../../entryability/ClashViewModel"
import { HomeCardFontSize, HomeCardPadding, HomeCardProxyFontSize } from "../../common/breakpoint/BreakPoint"
import { Xb_ToastUtil } from "xb_components"

@Component
struct CurrentConfiguration {

  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  // 收藏与ping延迟即时动作
  PromptAction:PromptAction = this.getUIContext()?.getPromptAction()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  //编辑按钮点击后显示编辑状态判定
  @Consume isShowHomeEdit: boolean


  build() {
    Column() {
      Column({ space: 4 }) {
        CardTitle({ title: $r('app.string.CurrentConfiguration') })
        Text(this.appConfig.currentProfileName ?? $r('app.string.config_name'))
          .fontSize(HomeCardProxyFontSize(this.widthBp, this.heightBp))
          .fontWeight(FontWeight.Bold)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('sys.color.font_primary'))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      Row() {
        Button($r('app.string.refresh_IP'))
          .height(32)
          .padding({ left: 14, right: 14 })
          .fontColor(this.icon_emphasize)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.home_card_background'))
          .onClick(() => {
            // 在home页添加按钮的半模拟态里和在编辑卡片状态时，无法操作，点击回调写在if判定里
            if (this.isShowHomeEdit == false) {
              ClashViewModel.updateProfileConfig(this.appConfig.currentProfileId ?? '')
              if (this.uiConfig.isVibrate) {
                customVibrator.vibratorTriggerOfHapticClockTimer()
              }
            }
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Start)
    }
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween)
    .padding(HomeCardPadding(this.widthBp, this.heightBp))
    .width('100%')
    .height('100%')
    .id('CurrentConfigurationId')
  }
}

export default CurrentConfiguration