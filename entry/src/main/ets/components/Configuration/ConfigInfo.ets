import {
  FONT_SIZE_16,
  BORDER_RADIUS_20,
  TEXT_AREA_MAX_LENGTH,
  LIST_ITEM_HEIGHT_45,
  TEXT_INPUT_HEIGHT,
  FONT_SIZE_14,
  LIST_ITEM_HEIGHT,
  convertTimeGapToMilliseconds,
} from "../../common/entity/Constants"
import { hilog } from "@kit.PerformanceAnalysisKit"
import { ConfigData } from "../../common/entity/PageArgumentEntity"
import { customVibrator } from "../../common/utils/VibratorUtil"
import { customSound } from "../../common/utils/SoundPoolUtil"
import { UIConfig } from "../../entryability/AppState"
import { customAnimationUtil } from "../../common/utils/Animation"
import { NavigationListPadding } from "../../common/breakpoint/BreakPoint"
import { pasteboard } from "@kit.BasicServicesKit"
import { Xb_ToastUtil } from "xb_components"
import SubscriptionCompatibilityService from "../../common/utils/SubscriptionCompatibilityService"

const componentName: string = 'ConfigInfo'

@Component
export struct ConfigInfo {
  @Consume('icon_emphasize')
  icon_emphasize: ResourceColor

  @Link @Watch("CalcMS") configData: ConfigData

  @State private heightOfTextPickerInTheListItem: number = LIST_ITEM_HEIGHT_45
  @State private fontSizeOfTextPickerInTheListItem: number = FONT_SIZE_16
  @State private fontWeightOfTextPickerInTheListItem: FontWeight = FontWeight.Medium
  @State private dividerOfTextPickerInTheListItem: DividerOptions | null = null
  @State private itemHeightOfTextPickerInTheListItem: number = FONT_SIZE_16 * 1.5
  @State private gradientHeightOfTextPickerInTheListItem: number = FONT_SIZE_16
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  private pageInfos: NavPathStack = AppStorage.get<NavPathStack>('NavPathStack') as NavPathStack
  @StorageLink('ShowConfigBindSheet') isShowConfigAddBindSheet: boolean = false
  @State isWaring: boolean = false

  build() {
    Scroll() {
      Column({ space: 14 }) {
        // 配置名称
        Column({ space: 6 }) {
          Text($r('app.string.config_name'))
            .fontColor($r('sys.color.font_secondary'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .padding({ left: 4 })
          TextInput({
            text: $$this.configData.configName,
            placeholder: $r('app.string.enter_configuration_name')
          })
            .width('100%')
            .height(TEXT_INPUT_HEIGHT)
            .padding({ left: 14, right: 14 })
            .borderRadius(16)
            .backgroundColor($r('app.color.container_background'))
            .id('text_input_url_config_name')
            .caretColor(this.icon_emphasize)
            .maxLength(TEXT_AREA_MAX_LENGTH)
            .enterKeyType(EnterKeyType.Next)
            .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
            .onSubmit(() => {
              focusControl.requestFocus('text_area_config_url')
              if (this.uiConfig.isVibrate) {
                customVibrator.vibratorTriggerOfHapticClockTimer()
              }
            })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 订阅链接
        Column({ space: 6 }) {
          Row() {
            Text('URL')
              .fontColor($r('sys.color.font_secondary'))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .padding({ left: 4 })
            Blank()
            PasteButton({
              text: PasteDescription.PASTE,
              buttonType: ButtonType.Capsule
            })
              .height(28)
              .fontSize(12)
              .backgroundColor($r('app.color.container_background'))
              .fontColor(this.icon_emphasize)
              .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                if (result === PasteButtonOnClickResult.SUCCESS) {
                  void this.pasteSubscriptionUrl()
                }
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          TextArea({
            text: $$this.configData.configUrl,
            placeholder: $r('app.string.resource_path_placeholder')
          })
            .width('100%')
            .height(108)
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(16)
            .backgroundColor($r('app.color.container_background'))
            .id('text_area_config_url')
            .caretColor(this.icon_emphasize)
            .maxLength(TEXT_AREA_MAX_LENGTH)
            .wordBreak(WordBreak.BREAK_ALL)
            .enterKeyType(this.configData.isConfigAutoUpdate ? EnterKeyType.Next : EnterKeyType.Done)
            .type(TextAreaType.URL)
            .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
            .onSubmit(() => {
              if (this.configData.isConfigAutoUpdate) {
                focusControl.requestFocus('text_input_auto_update_time')
              }
              if (this.uiConfig.isVibrate) {
                customVibrator.vibratorTriggerOfHapticClockTimer()
              }
            })
          Text('支持 Clash YAML / JSON / Base64 订阅链接，填写后点右上角保存')
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
            .padding({ left: 4 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 更新选项卡片（直接用 Column，彻底消除嵌套 List 导致的边距错位与裁切）
        Column() {
          // 禁用更新
          Row() {
            Text($r('app.string.disable_subscription_update'))
              .fontColor($r('sys.color.font_primary'))
              .fontSize(FONT_SIZE_16)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.configData.disableUpdate })
              .hitTestBehavior(HitTestMode.None)
              .selectedColor(this.icon_emphasize)
          }
          .width('100%')
          .height(52)
          .padding({ left: 16, right: 16 })
          .alignItems(VerticalAlign.Center)
          .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
          .onClick(() => {
            if (this.uiConfig.isVibrate) {
              customVibrator.vibratorTriggerOfHapticClockTimer()
            }
            this.getUIContext()?.animateTo({ duration: this.uiConfig.animationSpeed }, () => {
              this.configData.disableUpdate = !this.configData.disableUpdate
            })
          })

          Divider()
            .strokeWidth(0.5)
            .color($r('sys.color.comp_divider'))
            .margin({ left: 16, right: 16 })

          // 自动更新
          Row() {
            Text($r('app.string.auto_update_subscription'))
              .fontColor($r('sys.color.font_primary'))
              .fontSize(FONT_SIZE_16)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.configData.isConfigAutoUpdate })
              .hitTestBehavior(HitTestMode.None)
              .selectedColor(this.icon_emphasize)
          }
          .width('100%')
          .height(52)
          .padding({ left: 16, right: 16 })
          .alignItems(VerticalAlign.Center)
          .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
          .onClick(() => {
            if (this.uiConfig.isVibrate) {
              customVibrator.vibratorTriggerOfHapticClockTimer()
            }
            this.getUIContext()?.animateTo({ duration: this.uiConfig.animationSpeed, curve: Curve.Ease }, () => {
              this.configData.isConfigAutoUpdate = !this.configData.isConfigAutoUpdate
            })
          })

          // 自动更新间隔
          if (this.configData.isConfigAutoUpdate) {
            Divider()
              .strokeWidth(0.5)
              .color($r('sys.color.comp_divider'))
              .margin({ left: 16, right: 16 })

            Row() {
              Text($r('app.string.subscription_update_interval'))
                .fontColor($r('sys.color.font_primary'))
                .fontSize(FONT_SIZE_16)
              Blank()
              Row({ space: 6 }) {
                if (this.isWaring) {
                  Text('最小值为1').fontSize(12).fontColor(Color.Orange)
                }
                TextInput({
                  text: this.configData.configAutoUpdateTimeGapValue?.toString(),
                  placeholder: $r('app.string.text_input_placeholder')
                })
                  .width(50)
                  .height(30)
                  .padding(0)
                  .fontColor($r('sys.color.font_secondary'))
                  .fontSize(FONT_SIZE_16)
                  .lineHeight(FONT_SIZE_16)
                  .placeholderFont({ size: FONT_SIZE_14 })
                  .textAlign(TextAlign.Center)
                  .backgroundColor(Color.Transparent)
                  .borderRadius(0)
                  .border({
                    color: { top: Color.Transparent, bottom: this.icon_emphasize },
                    width: { top: 1, bottom: 1 },
                    style: { top: null, right: null, bottom: BorderStyle.Solid, left: null }
                  })
                  .id('text_input_auto_update_time')
                  .caretColor(this.icon_emphasize)
                  .maxLength(5)
                  .enterKeyType(EnterKeyType.Done)
                  .type(InputType.Number)
                  .onChange((text: string) => {
                    const digitsOnly = text.replace(/[^0-9]/g, '')
                    const parsed = parseInt(digitsOnly, 10)
                    if (!digitsOnly || Number.isNaN(parsed) || parsed < 1) {
                      this.configData.configAutoUpdateTimeGapValue = 1
                      this.getUIContext().animateTo({ duration: 400, curve: Curve.Ease }, () => {
                        this.isWaring = true
                      })
                    } else {
                      this.configData.configAutoUpdateTimeGapValue = parsed
                      setTimeout(() => {
                        this.getUIContext().animateTo({ duration: 400, curve: Curve.Ease }, () => {
                          this.isWaring = false
                        })
                      }, 1400)
                    }
                    this.CalcMS()
                  })
                  .onSubmit(() => {
                    if (this.uiConfig.isVibrate) {
                      customVibrator.vibratorTriggerOfHapticClockTimer()
                    }
                  })
                TextPicker({
                  range: $r('app.strarray.config_auto_update_text_picker'),
                  selected: $$this.configData.configAutoUpdateTimeGapTextPickerIndex
                })
                  .canLoop(false)
                  .width(60)
                  .height(this.heightOfTextPickerInTheListItem)
                  .defaultPickerItemHeight(this.itemHeightOfTextPickerInTheListItem)
                  .gradientHeight(this.gradientHeightOfTextPickerInTheListItem)
                  .selectedTextStyle({
                    color: this.icon_emphasize,
                    font: {
                      size: this.fontSizeOfTextPickerInTheListItem,
                      weight: this.fontWeightOfTextPickerInTheListItem
                    }
                  })
                  .divider(this.dividerOfTextPickerInTheListItem)
                  .onChange(() => {
                    if (this.uiConfig.isVibrate) {
                      customVibrator.vibratorTriggerOfHapticClockTimer()
                    }
                    if (this.uiConfig.isSound) {
                      customSound.playAudioForSoundPool()
                    }
                    this.CalcMS()
                  })
                  .onTouch((event: TouchEvent) => {
                    let ctx = this.getUIContext()
                    if (event.type === TouchType.Down) {
                      ctx.animateTo({ duration: this.uiConfig.animationSpeed, curve: Curve.Ease }, () => {
                        this.heightOfTextPickerInTheListItem = 100
                        this.fontSizeOfTextPickerInTheListItem = FONT_SIZE_16 * 1.5
                        this.fontWeightOfTextPickerInTheListItem = FontWeight.Bold
                        this.dividerOfTextPickerInTheListItem = {
                          strokeWidth: 1,
                          startMargin: 5,
                          endMargin: 5,
                          color: this.icon_emphasize
                        }
                        this.itemHeightOfTextPickerInTheListItem = FONT_SIZE_16 * 2
                        this.gradientHeightOfTextPickerInTheListItem = FONT_SIZE_16 * 2
                      })
                    } else if (event.type === TouchType.Up) {
                      ctx.animateTo({ duration: this.uiConfig.animationSpeed, curve: Curve.Ease }, () => {
                        this.heightOfTextPickerInTheListItem = LIST_ITEM_HEIGHT
                        this.fontSizeOfTextPickerInTheListItem = FONT_SIZE_16
                        this.fontWeightOfTextPickerInTheListItem = FontWeight.Medium
                        this.dividerOfTextPickerInTheListItem = null
                        this.itemHeightOfTextPickerInTheListItem = FONT_SIZE_16 * 1.5
                        this.gradientHeightOfTextPickerInTheListItem = FONT_SIZE_16
                      })
                    }
                  })
              }
              .width('auto')
            }
            .width('100%')
            .height(this.heightOfTextPickerInTheListItem + 8)
            .padding({ left: 16, right: 16 })
            .alignItems(VerticalAlign.Center)
            .animation({ duration: this.uiConfig.animationSpeed, curve: Curve.Ease })
          }

          // 编辑配置内容
          if (this.configData.configId !== 'new' && !this.configData.isNewConfig) {
            Divider()
              .strokeWidth(0.5)
              .color($r('sys.color.comp_divider'))
              .margin({ left: 16, right: 16 })

            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.doc_plaintext_and_pencil'))
                .fontSize(22)
                .fontColor([this.icon_emphasize])
                .transition(customAnimationUtil.isScaleTranIcon(10, this.uiConfig))
              Text($r('app.string.edit_config'))
                .fontWeight(FontWeight.Medium)
                .fontSize(16)
                .fontColor($r('sys.color.font_primary'))
              Blank()
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(20)
                .fontColor([$r('sys.color.icon_tertiary')])
            }
            .height(52)
            .width('100%')
            .padding({ left: 16, right: 16 })
            .alignItems(VerticalAlign.Center)
            .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
            .onClick(() => {
              this.isShowConfigAddBindSheet = false
              this.pageInfos.pushPathByName('EditConfigContent', this.configData.configId, true)
            })
          }
        }
        .width('100%')
        .backgroundColor($r('app.color.container_background'))
        .borderRadius(BORDER_RADIUS_20)
      }
      .width('100%')
      .padding({
        left: NavigationListPadding(this.widthBp, this.heightBp),
        right: NavigationListPadding(this.widthBp, this.heightBp),
        top: 6,
        bottom: 24
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
    .backgroundColor($r('app.color.background'))
  }

  aboutToAppear(): void {
    hilog.info(0xCA1A, componentName, `#aboutToAppear executed`)
    if (this.uiConfig.isSound) {
      customSound.initSoundPool(3, 'beat_short.wav')
    }
  }

  aboutToDisappear(): void {
    hilog.info(0xCA1A, componentName, `#aboutToDisappear executed`)
    customSound.destroySoundPool()
  }

  private async pasteSubscriptionUrl(): Promise<void> {
    try {
      const data = await pasteboard.getSystemPasteboard().getData()
      const plainText = (data.getPrimaryText() ?? '').trim()
      if (!plainText) {
        Xb_ToastUtil.showToast({ message: '剪贴板为空', duration: 1500 })
        return
      }
      const extracted = SubscriptionCompatibilityService.extractSubscriptionFromClipboardText(plainText)
      if (extracted) {
        this.configData.configUrl = extracted.url
        if (!this.configData.configName.trim() && extracted.name) {
          this.configData.configName = extracted.name
        }
        Xb_ToastUtil.showToast({ message: '已自动提取并填充订阅链接', duration: 1600 })
      } else {
        this.configData.configUrl = plainText
        Xb_ToastUtil.showToast({ message: '已粘贴剪贴板文本', duration: 1500 })
      }
    } catch (_) {
      Xb_ToastUtil.showToast({ message: '读取剪贴板失败', duration: 1500 })
    }
  }

  CalcMS() {
    this.configData.configAutoUpdateTimeGapMs = convertTimeGapToMilliseconds(
      this.configData.configAutoUpdateTimeGapValue ?? 10,
      this.configData.configAutoUpdateTimeGapTextPickerIndex
    )
  }
}
