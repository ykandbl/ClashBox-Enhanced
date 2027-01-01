import { fileIo as fs } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { getHome } from 'proxy_core'
import { Xb_Copy } from 'xb_components/src/main/ets/utils/ClipBoardUtil'
import { Xb_ToastUtil } from 'xb_components'
import {
  BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
  TAB_CONTENT_TITLE_HEIGHT
} from '../../common/entity/Constants'
import { NeedClearMoreStack, PageMargin } from '../../common/breakpoint/BreakPoint'
import { AppConfig, UIConfig } from '../../entryability/AppState'
import { MoreTop } from './MoreTopBuilder'
import {
  filterParsedRules,
  ParsedRuleEntry,
  parseRuntimeRulesFromYaml
} from '../../common/utils/QuickRuleHelpers'
import { RuleTemplateService } from '../../common/utils/RuleTemplateService'

@Builder
export function ActiveRulesBuilder(name: string, param: Object) {
  ActiveRulesPage()
}

interface RuleFilterChip {
  key: 'all' | 'direct' | 'proxy' | 'reject'
  label: string
}

const RULE_FILTER_CHIPS: RuleFilterChip[] = [
  { key: 'all', label: '全部' },
  { key: 'direct', label: '直连' },
  { key: 'proxy', label: '代理' },
  { key: 'reject', label: '拦截' }
]

@Component
struct ActiveRulesPage {
  private pageInfos: NavPathStack = AppStorage.get<NavPathStack>('NavPathStack') as NavPathStack
  private morePageInfos: NavPathStack = AppStorage.get<NavPathStack>('MoreNavPathStack') as NavPathStack
  @Consume('icon_emphasize') icon_emphasize: ResourceColor
  @Consume isSecondary: boolean
  @Consume curYOffset: number
  @StorageProp('topRectHeight') topRectHeight: number = 0
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig()
  @StorageLink('ruleTemplateRevision') @Watch('onRulesRevisionChange') ruleTemplateRevision: number = 0

  @State allRules: ParsedRuleEntry[] = []
  @State loading: boolean = true
  @State sourceLabel: string = ''
  @State customRuleCount: number = 0
  @State query: string = ''
  @State selectedCategory: 'all' | 'direct' | 'proxy' | 'reject' = 'all'

  aboutToAppear(): void {
    void this.loadActiveRules()
  }

  private onRulesRevisionChange(): void {
    void this.loadActiveRules()
  }

  private async loadActiveRules(): Promise<void> {
    this.loading = true
    this.customRuleCount = RuleTemplateService.enabledRules().length
    try {
      const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
      const profileId = this.appConfig.currentProfileId
      if (!hostContext || !profileId) {
        this.allRules = []
        this.sourceLabel = '尚未选中可用配置'
        return
      }
      const home = await getHome(hostContext)
      const runtimePath = `${home}/profiles/${profileId}/runtime.yaml`
      const rawPath = `${home}/profiles/${profileId}/config.yaml`
      let targetPath = ''
      let label = ''
      if (await fs.access(runtimePath)) {
        targetPath = runtimePath
        label = '当前运行时规则（runtime.yaml）'
      } else if (await fs.access(rawPath)) {
        targetPath = rawPath
        label = '订阅原始规则（config.yaml）'
      } else {
        this.allRules = []
        this.sourceLabel = '未找到当前配置的规则文件'
        return
      }
      const content = await fs.readText(targetPath)
      this.allRules = parseRuntimeRulesFromYaml(content)
      this.sourceLabel = label
    } catch (_) {
      this.allRules = []
      this.sourceLabel = '读取当前规则失败'
    } finally {
      this.loading = false
    }
  }

  private filteredRules(): ParsedRuleEntry[] {
    return filterParsedRules(this.allRules, this.query, this.selectedCategory)
  }

  private countByCategory(category: 'all' | 'direct' | 'proxy' | 'reject'): number {
    if (category === 'all') return this.allRules.length
    let count = 0
    for (let i = 0; i < this.allRules.length; i++) {
      if (this.allRules[i].category === category) count++
    }
    return count
  }

  private categoryColor(category: 'direct' | 'proxy' | 'reject'): string {
    if (category === 'direct') return '#20A464'
    if (category === 'reject') return '#E84040'
    return '#0A59F7'
  }

  private openRuleTemplates(): void {
    if (this.widthBp < 2) {
      this.pageInfos.pushPathByName('RuleTemplates', null, true)
    } else {
      this.morePageInfos.pushPathByName('RuleTemplates', null, true)
    }
  }

  private openRuleTest(): void {
    if (this.widthBp < 2) {
      this.pageInfos.pushPathByName('rule_test', null, true)
    } else {
      this.morePageInfos.pushPathByName('rule_test', null, true)
    }
  }

  build() {
    NavDestination() {
      Stack() {
        MoreTop({
          title: '分流规则',
          icon1: $r('sys.symbol.square_and_pencil'),
          icon2: $r('sys.symbol.arrow_clockwise'),
          onClick1: () => {
            this.openRuleTemplates()
          },
          onClick2: () => {
            void this.loadActiveRules()
          }
        })

        Column({ space: 8 }) {
          Blank().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 4)

          // 搜索与域名命中测试输入框
          Column({ space: 8 }) {
            Search({ value: this.query, placeholder: '输入域名、关键词或策略名排查命中规则...' })
              .height(38)
              .backgroundColor($r('app.color.container_background'))
              .onChange((value: string) => {
                this.query = value
              })

            Row({ space: 6 }) {
              ForEach(RULE_FILTER_CHIPS, (chip: RuleFilterChip) => {
                Text(`${chip.label} ${this.countByCategory(chip.key)}`)
                  .fontSize(12)
                  .fontWeight(this.selectedCategory === chip.key ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedCategory === chip.key ? Color.White : $r('sys.color.font_secondary'))
                  .backgroundColor(this.selectedCategory === chip.key
                    ? this.icon_emphasize
                    : $r('app.color.container_background'))
                  .borderRadius(14)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .onClick(() => {
                    this.selectedCategory = chip.key
                  })
              }, (chip: RuleFilterChip) => chip.key)
              Blank()
              Text('匹配测试')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.icon_emphasize)
                .backgroundColor('#160A59F7')
                .borderRadius(14)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .onClick(() => {
                  this.openRuleTest()
                })
            }
            .width('100%')

            Row() {
              Text(this.sourceLabel || '读取中...')
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`自定义规则 ${this.customRuleCount} 条`)
                .fontSize(12)
                .fontColor(this.icon_emphasize)
                .onClick(() => this.openRuleTemplates())
            }
            .width('100%')
          }
          .padding({
            left: PageMargin(this.widthBp, this.heightBp),
            right: PageMargin(this.widthBp, this.heightBp)
          })

          if (this.loading) {
            Column({ space: 8 }) {
              LoadingProgress().width(32).height(32).color(this.icon_emphasize)
              Text('正在加载生效规则...').fontSize(14).fontColor($r('sys.color.font_secondary'))
            }
            .layoutWeight(1)
            .width('100%')
            .justifyContent(FlexAlign.Center)
          } else if (this.filteredRules().length === 0) {
            Column({ space: 6 }) {
              Text(this.allRules.length === 0 ? '暂无可查看的规则' : '没有匹配的规则')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
              Text(this.allRules.length === 0
                ? '请先在配置页选择或加载一个订阅配置'
                : '换个域名关键词或切换上方分类再试试')
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
            }
            .layoutWeight(1)
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding(24)
          } else {
            List({ space: 8 }) {
              ForEach(this.filteredRules(), (item: ParsedRuleEntry) => {
                ListItem() {
                  Row({ space: 10 }) {
                    Text(`#${item.index}`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_tertiary'))
                      .width(34)

                    Column({ space: 3 }) {
                      Text(item.payload)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.font_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Row({ space: 6 }) {
                        Text(item.type)
                          .fontSize(11)
                          .fontColor($r('sys.color.font_secondary'))
                        if (item.extra.length > 0) {
                          Text(item.extra)
                            .fontSize(11)
                            .fontColor($r('sys.color.font_tertiary'))
                        }
                      }
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text(item.target)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.categoryColor(item.category))
                      .backgroundColor(`${this.categoryColor(item.category)}1A`)
                      .borderRadius(10)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                  .backgroundColor($r('app.color.container_background'))
                  .borderRadius(BORDER_RADIUS_20)
                  .onClick(() => {
                    Xb_Copy(item.raw)
                    Xb_ToastUtil.showToast({ message: `已复制规则：${item.raw}`, duration: 1500 })
                  })
                }
              }, (item: ParsedRuleEntry) => `${item.index}-${item.raw}`)
            }
            .width('100%')
            .layoutWeight(1)
            .padding({
              left: PageMargin(this.widthBp, this.heightBp),
              right: PageMargin(this.widthBp, this.heightBp)
            })
            .contentEndOffset(CONTENT_END_OFFSET_150)
            .edgeEffect(this.uiConfig.isAnimation ? EdgeEffect.Spring : null)
            .onDidScroll((_xOffset: number, yOffset: number): void => {
              if (this.uiConfig.isAnimation) {
                this.curYOffset += yOffset
              }
            })
          }
        }
        .width('100%')
        .height('100%')
      }
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
    .onBackPressed(() => {
      if (NeedClearMoreStack(this.widthBp, this.heightBp)) {
        this.pageInfos.clear()
        this.isSecondary = false
        return true
      } else if (this.widthBp < 2) {
        this.pageInfos.pop(true)
        return true
      } else {
        this.morePageInfos.pop(true)
        return true
      }
    })
  }
}

export default ActiveRulesPage
