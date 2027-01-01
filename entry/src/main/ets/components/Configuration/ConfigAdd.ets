
import {
  APP_LINKING,
  BIND_SHEET_CONTAINER_HEIGHT,
  BIND_SHEET_DRAG_BAR_HEIGHT,
  BIND_SHEET_MAIN_FONTSIZE,
  BIND_SHEET_MAIN_FONT_WEIGHT,
  BIND_SHEET_SUB_FONTSIZE,
  BIND_SHEET_TITLE_CONTAINER_HEIGHT,
  BORDER_RADIUS_20, LIST_ITEM_HEIGHT,
  LIST_ITEM_PADDING,
  LIST_SPACE,
  RouteName
} from "../../common/entity/Constants";
import { hilog } from "@kit.PerformanceAnalysisKit";
import { BindSheetTitleCustomBuilder, ExperimentalFunction } from "../Common/Common";
import { UIConfig } from "../../entryability/AppState";
import { customAnimationUtil } from "../../common/utils/Animation";
import { NavigationListPadding } from "../../common/breakpoint/BreakPoint";
import { ConfigData } from "../../common/entity/PageArgumentEntity";
import { scanCore, scanBarcode, detectBarcode } from '@kit.ScanKit'; // 导入默认界面扫码与图库识码
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { Xb_ToastUtil } from "xb_components";
import SubscriptionCompatibilityService from "../../common/utils/SubscriptionCompatibilityService";

interface ConfigAddType {
  symbolStart?: Resource,
  text: ResourceStr,
  subtitle: string,
  navPathStackName?: RouteName,
  isExperimentalFunction: boolean,
  symbolEnd?: Resource
}

const componentName: string = 'ConfigAdd'

@Component
export struct ConfigAdd {

  /* 是否开启 配置页 `bindSheet` 组件的前景模糊 */
  @Consume('isEnableConfigPageBindSheetForegroundBlur') isEnableConfigPageBindSheetForegroundBlur: boolean
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  /* 主题色 */
  @Consume('icon_emphasize') icon_emphasize: ResourceColor

  /* List 相关 */
  private configAddTypeArray: Array<ConfigAddType> = [
    {
      symbolStart: $r('sys.symbol.paperclip'),
      text: $r('app.string.Import_from_url'),
      subtitle: '输入 Clash YAML / JSON / Base64 订阅链接',
      navPathStackName: RouteName.IMPORT_CONFIG_FROM_URL,
      isExperimentalFunction: false,
      symbolEnd: $r('sys.symbol.chevron_right')
    },
    {
      symbolStart: $r('sys.symbol.qrcode'),
      text: $r('app.string.import_from_QR_code'),
      subtitle: '相机扫描订阅二维码快速填充链接',
      navPathStackName: RouteName.IMPORT_CONFIG_FROM_QR_CODE,
      isExperimentalFunction: false,
      symbolEnd: $r('sys.symbol.chevron_right')
    },
    {
      symbolStart: $r('sys.symbol.picture'),
      text: '从相册识码导入',
      subtitle: '选择相册中的订阅二维码图片自动识别链接',
      navPathStackName: undefined,
      isExperimentalFunction: false,
      symbolEnd: $r('sys.symbol.chevron_right')
    },
    {
      symbolStart: $r('sys.symbol.doc_text_fill'),
      text: $r('app.string.import_from_file'),
      subtitle: '从本地文件导入 YAML 配置',
      navPathStackName: RouteName.IMPORT_CONFIG_FROM_FILE,
      isExperimentalFunction: false,
      symbolEnd: $r('sys.symbol.chevron_right')
    },
  ]

  /* NV路由 相关 */
  // 路由栈
  @Consume('configAddPageInfos') configAddPageInfos: NavPathStack

  // NV title Builder
  @State subTitle: string | Resource = 'subTitle'

  build() {
    Column(){
      // NV路由 START
      Navigation(this.configAddPageInfos){
        // 添加配置几种方式的ListItem START
        List({ space: 12 }) {
          // 剪贴板一键粘贴导入卡片（使用鸿蒙 PasteButton 安全控件，零剪贴板权限弹窗）
          ListItem() {
            Row({ space: 12 }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                  .fontSize(22)
                  .fontColor([this.icon_emphasize])
              }
              .width(42)
              .height(42)
              .borderRadius(12)
              .backgroundColor($r('app.color.settings_container_background'))

              Column({ space: 3 }) {
                Text('从剪贴板快速导入')
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text('自动提取复制的订阅链接或 clash:// 链接')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              PasteButton({
                icon: PasteIconStyle.LINES,
                text: PasteDescription.PASTE,
                buttonType: ButtonType.Capsule
              })
                .height(34)
                .fontSize(13)
                .backgroundColor(this.icon_emphasize)
                .fontColor(Color.White)
                .iconColor(Color.White)
                .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                  if (result === PasteButtonOnClickResult.SUCCESS) {
                    void this.importFromClipboard()
                  } else {
                    Xb_ToastUtil.showToast({ message: '剪贴板读取失败，请直接进入链接导入手动粘贴', duration: 2000 })
                  }
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .alignItems(VerticalAlign.Center)
          }
          .backgroundColor($r('app.color.container_background'))
          .width('100%')
          .borderRadius(BORDER_RADIUS_20)

          ForEach(this.configAddTypeArray, (item: ConfigAddType, index: number) => {
            ListItem() {
              Row({ space: 14 }) {
                Stack() {
                  SymbolGlyph(item.symbolStart)
                    .fontSize(22)
                    .fontColor([this.icon_emphasize])
                    .transition(customAnimationUtil.isScaleTranIcon(10, this.uiConfig))
                }
                .width(42)
                .height(42)
                .borderRadius(12)
                .backgroundColor($r('app.color.settings_container_background'))

                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(item.text)
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (item.isExperimentalFunction) {
                      ExperimentalFunction()
                    }
                  }
                  Text(item.subtitle)
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SymbolGlyph(item.symbolEnd)
                  .fontSize(20)
                  .fontColor([$r('sys.color.icon_tertiary')])
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .alignItems(VerticalAlign.Center)
            }
            .backgroundColor($r('app.color.container_background'))
            .width('100%')
            .clickEffect(customAnimationUtil.isClickEffect(this.uiConfig))
            .borderRadius(BORDER_RADIUS_20)
            .onClick(() => {
              hilog.info(0xC020, componentName, `#ListItem#onClick(): NavPathStack.pushDestinationByName(${item?.navPathStackName}, null})`)
              if (item.navPathStackName === RouteName.IMPORT_CONFIG_FROM_QR_CODE) {
                this.importFromQR()
              } else if (item.navPathStackName === undefined) {
                void this.importFromAlbumQR()
              } else {
                const params: ConfigData = {
                  configId: 'new',
                  isNewConfig: true,
                  configName: '',
                  configUrl: '',
                  disableUpdate: false,
                  isConfigAutoUpdate: false,
                  lastUpdateDateTime: 0,
                  updateTime: 0,
                }
                this.configAddPageInfos.pushPathByName(item?.navPathStackName, params, true)
              }
            })
          })
        }
        .width('100%')
        .layoutWeight(1)
        .padding({
          left: NavigationListPadding(this.widthBp, this.heightBp),
          right: NavigationListPadding(this.widthBp, this.heightBp),
          top: 4,
          bottom: 20
        })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
        .edgeEffect(EdgeEffect.Spring)
        // 添加配置几种方式的ListItem END
      }
      .title(
        {
          builder: BindSheetTitleCustomBuilder({
            pageInfos: this.configAddPageInfos,
            isSubPage: false,
            mainTitle: $r('app.string.add_config'),
            needSetHeight: true,
            mainTitleFontWeight: BIND_SHEET_MAIN_FONT_WEIGHT,
            mainTitleFontSize: BIND_SHEET_MAIN_FONTSIZE,
            subTitleFontSize: BIND_SHEET_SUB_FONTSIZE,
            padding: {
              left: NavigationListPadding(this.widthBp, this.heightBp),
              right: NavigationListPadding(this.widthBp, this.heightBp)
            },
            menus: []
          }),
          // height + 16 是因为设计稿里这56 没包含了dragBar的高度（16）
          height: BIND_SHEET_TITLE_CONTAINER_HEIGHT + BIND_SHEET_DRAG_BAR_HEIGHT
        },
        {
          // barStyle: BarStyle.STACK,
        })
      .height('100%')
      .mode(NavigationMode.Stack)
      .hideBackButton(true)
      .navBarWidthRange([255, '100%'])
      .foregroundBlurStyle(this.isEnableConfigPageBindSheetForegroundBlur ? BlurStyle.Thin : BlurStyle.NONE,{ colorMode: ThemeColorMode.SYSTEM, adaptiveColor: AdaptiveColor.DEFAULT, scale: 0.3 })
      .animation({ duration: this.uiConfig.animationSpeed, curve: Curve.Ease })
      // NV路由 END
    }
    .width('100%')
    .height('100%')

  }

  aboutToAppear(): void {
    hilog.info(0xC020, componentName, `#aboutToAppear executed`)
  }

  private async importFromClipboard(): Promise<void> {
    try {
      const data = await pasteboard.getSystemPasteboard().getData()
      const plainText = data.getPrimaryText() ?? ''
      const extracted = SubscriptionCompatibilityService.extractSubscriptionFromClipboardText(plainText)
      if (!extracted) {
        Xb_ToastUtil.showToast({ message: '剪贴板中未识别到有效的 http(s) 或 clash:// 订阅链接', duration: 2200 })
        return
      }
      const params: ConfigData = {
        configId: 'new',
        isNewConfig: true,
        configName: extracted.name,
        configUrl: extracted.url,
        disableUpdate: false,
        isConfigAutoUpdate: false,
        lastUpdateDateTime: 0,
        updateTime: 0,
      }
      this.configAddPageInfos.pushPathByName(RouteName.IMPORT_CONFIG_FROM_URL, params, true)
    } catch (error) {
      hilog.warn(0xC020, componentName, `读取剪贴板订阅失败: ${(error as Error)?.message ?? ''}`)
      Xb_ToastUtil.showToast({ message: '未能读取剪贴板内容，请手动粘贴', duration: 2000 })
    }
  }

  aboutToDisappear(): void {
    hilog.info(0xC020, componentName, `#aboutToDisappear executed`)
    this.configAddPageInfos.clear(true)
    hilog.info(0xC020, componentName, `#aboutToDisappear#NV路由configAddPageInfos已清空！`)
  }

  importFromQR() {
    // 定义扫码参数options
    let options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.ALL],
      enableMultiMode: true,
      enableAlbum: true
    };
    try {
      if (canIUse("SystemCapability.Multimedia.Scan.ScanBarcode")) {
        scanBarcode.startScanForResult(this.getUIContext().getHostContext(), options,
          (error: BusinessError, result: scanBarcode.ScanResult) => {
            if (error) {
              hilog.error(0x0001, '[Scan CPSample]',
                `Failed to get ScanResult by callback with options. Code: ${error.code}, message: ${error.message}`);
              return;
            }
            this.handleScannedQrContent(result.originalValue)
          })
      } else {
        Xb_ToastUtil.showToast({ message: '当前设备不支持扫码能力，请改用剪贴板或链接导入', duration: 2200 })
        hilog.error(0x0001, '[Scan CPSample]',
          `Failed to get ScanResult by callback with options, because unsupported SystemCapability.`);
      }
    } catch (error) {
      hilog.error(0x0001, '[Scan CPSample]',
        `Failed to start the scanning service. Code:${error.code}, message: ${error.message}`);
    }
  }

  private handleScannedQrContent(originalUrl: string): void {
    const raw = (originalUrl ?? '').trim()
    if (!raw) {
      Xb_ToastUtil.showToast({ message: '二维码内容为空', duration: 1800 })
      return
    }
    let newUrl = ''
    let configName = ''
    if (raw.startsWith(APP_LINKING)) {
      const queryPart = raw.split('?configUrl=')[1] ?? ''
      const splitParts = queryPart.split('&configName=')
      newUrl = decodeURIComponent(splitParts[0] ?? '')
      configName = decodeURIComponent(splitParts[1] ?? '')
    } else {
      const extracted = SubscriptionCompatibilityService.extractSubscriptionFromClipboardText(raw)
      if (extracted) {
        newUrl = extracted.url
        configName = extracted.name
      } else {
        newUrl = this.processUrlByQueryIdentifier(raw)
      }
    }
    const params: ConfigData = {
      configId: 'newQR',
      isNewConfig: true,
      configName,
      configUrl: newUrl,
      disableUpdate: false,
      isConfigAutoUpdate: false,
      lastUpdateDateTime: 0,
      updateTime: 0,
    }
    this.configAddPageInfos.pushPathByName('ImportConfigFromURL', params, true)
  }

  private async importFromAlbumQR(): Promise<void> {
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      Xb_ToastUtil.showToast({ message: '当前设备不支持相册识码，请使用链接或剪贴板导入', duration: 2200 })
      return
    }
    try {
      const photoPicker = new photoAccessHelper.PhotoViewPicker()
      const selectOptions = new photoAccessHelper.PhotoSelectOptions()
      selectOptions.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
      selectOptions.maxSelectNumber = 1
      const selectResult = await photoPicker.select(selectOptions)
      const uri = selectResult?.photoUris?.[0] ?? ''
      if (!uri) return

      const inputImage: detectBarcode.InputImage = { uri: uri }
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.ALL],
        enableMultiMode: false,
        enableAlbum: false
      }
      const results = await detectBarcode.decode(inputImage, options)
      if (!results || results.length === 0 || !results[0]?.originalValue) {
        Xb_ToastUtil.showToast({ message: '未在该图片中识别到订阅二维码', duration: 2200 })
        return
      }
      this.handleScannedQrContent(results[0].originalValue)
    } catch (err) {
      const error = err as BusinessError
      hilog.warn(0xC020, componentName, `相册识码失败 code=${error.code}, msg=${error.message}`)
      Xb_ToastUtil.showToast({ message: '相册识码失败，请确认图片包含清晰二维码', duration: 2200 })
    }
  }

  /**
   * 规整扫码订阅链接：仅剔除 flag 查询参数，保留 token 等其余查询参数与片段。
   */
  processUrlByQueryIdentifier(url: string): string {
    return SubscriptionCompatibilityService.stripFlagQueryParam(url);
  }
}
