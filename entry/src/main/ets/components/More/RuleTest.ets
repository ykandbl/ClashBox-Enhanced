import { CoreRuleMatchResult } from 'proxy_core';
import { LengthMetrics } from '@kit.ArkUI';
import { Xb_ToastUtil } from 'xb_components';
import { Xb_Copy } from 'xb_components/src/main/ets/utils/ClipBoardUtil';
import {
  BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
  TAB_CONTENT_TITLE_HEIGHT
} from '../../common/entity/Constants';
import { PageMargin } from '../../common/breakpoint/BreakPoint';
import ClashViewModel from '../../entryability/ClashViewModel';
import { MoreTop } from './MoreTopBuilder';

@Builder
export function RuleTestBuilder(name: string, param: Object) {
  RuleTestPage()
}

const SAMPLE_TARGETS: string[] = [
  'chatgpt.com',
  'claude.ai',
  'gemini.google.com',
  'youtube.com',
  'netflix.com',
  'baidu.com',
  '1.1.1.1'
];

@Component
struct RuleTestPage {
  @Consume('icon_emphasize') icon_emphasize: ResourceColor;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1;
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0;

  @State targetInput: string = '';
  @State portInput: string = '443';
  @State network: 'tcp' | 'udp' = 'tcp';
  @State testing: boolean = false;
  @State result?: CoreRuleMatchResult = undefined;
  @State history: CoreRuleMatchResult[] = [];

  private async runTest(): Promise<void> {
    const trimmed = this.targetInput.trim();
    if (!trimmed) {
      Xb_ToastUtil.showToast({ message: '请输入要测试的域名或 IP', duration: 1800 });
      return;
    }
    const parsedPort = parseInt(this.portInput.trim(), 10);
    const port = Number.isFinite(parsedPort) && parsedPort > 0 && parsedPort <= 65535 ? parsedPort : 443;
    this.testing = true;
    try {
      const res = await ClashViewModel.testRuleMatch(trimmed, port, this.network);
      if (res.error) {
        Xb_ToastUtil.showToast({ message: res.error, duration: 2200 });
        return;
      }
      this.result = res;
      const next = [res, ...this.history.filter((h: CoreRuleMatchResult) =>
        !(h.target === res.target && h.port === res.port && h.network === res.network))];
      this.history = next.slice(0, 12);
    } catch (err) {
      Xb_ToastUtil.showToast({
        message: '核心未就绪，请先加载配置后再测试规则匹配',
        duration: 2400
      });
    } finally {
      this.testing = false;
    }
  }

  private modeLabel(mode: string): string {
    const lower = (mode || '').toLowerCase();
    if (lower === 'rule') return '规则模式 (Rule)';
    if (lower === 'global') return '全局代理 (Global)';
    if (lower === 'direct') return '全局直连 (Direct)';
    return mode || '未知';
  }

  private outboundColor(node: string): ResourceColor {
    const upper = (node || '').toUpperCase();
    if (upper === 'DIRECT') return '#20A464';
    if (upper === 'REJECT' || upper === 'REJECT-DROP') return '#E84040';
    return this.icon_emphasize;
  }

  build() {
    NavDestination() {
      Stack() {
        MoreTop({
          title: '规则匹配测试'
        })

        List({ space: 12 }) {
          ListItem() {
            Row().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 2)
          }

          // 输入与参数卡片
          ListItem() {
            Column({ space: 12 }) {
              TextInput({ text: this.targetInput, placeholder: '输入域名、URL 或 IP（如 chatgpt.com）' })
                .height(42)
                .backgroundColor($r('app.color.settings_container_background'))
                .borderRadius(12)
                .onChange((val: string) => {
                  this.targetInput = val;
                })
                .onSubmit(() => {
                  void this.runTest();
                })

              Row({ space: 10 }) {
                TextInput({ text: this.portInput, placeholder: '端口 443' })
                  .type(InputType.Number)
                  .width(96)
                  .height(38)
                  .backgroundColor($r('app.color.settings_container_background'))
                  .borderRadius(12)
                  .onChange((val: string) => {
                    this.portInput = val;
                  })

                Row({ space: 4 }) {
                  Text('TCP')
                    .fontSize(12.5)
                    .fontWeight(this.network === 'tcp' ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.network === 'tcp' ? Color.White : $r('sys.color.font_secondary'))
                    .backgroundColor(this.network === 'tcp' ? this.icon_emphasize : $r('app.color.settings_container_background'))
                    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                    .borderRadius(10)
                    .onClick(() => { this.network = 'tcp'; })

                  Text('UDP')
                    .fontSize(12.5)
                    .fontWeight(this.network === 'udp' ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.network === 'udp' ? Color.White : $r('sys.color.font_secondary'))
                    .backgroundColor(this.network === 'udp' ? this.icon_emphasize : $r('app.color.settings_container_background'))
                    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                    .borderRadius(10)
                    .onClick(() => { this.network = 'udp'; })
                }

                Blank()

                Button(this.testing ? '测试中…' : '测试匹配')
                  .height(38)
                  .fontSize(13.5)
                  .fontColor(Color.White)
                  .backgroundColor(this.icon_emphasize)
                  .enabled(!this.testing)
                  .onClick(() => {
                    void this.runTest();
                  })
              }
              .width('100%')

              // 快捷示例域名
              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                ForEach(SAMPLE_TARGETS, (sample: string) => {
                  Text(sample)
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                    .backgroundColor($r('app.color.settings_container_background'))
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(12)
                    .onClick(() => {
                      this.targetInput = sample;
                      void this.runTest();
                    })
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
          }

          // 当前匹配结果卡片
          if (this.result) {
            ListItem() {
              Column({ space: 10 }) {
                Row() {
                  Text('匹配结果')
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('sys.color.font_primary'))
                  Blank()
                  Text(this.modeLabel(this.result.mode))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                }
                .width('100%')

                Row() {
                  Text('最终出站')
                    .fontSize(13.5)
                    .fontColor($r('sys.color.font_secondary'))
                  Blank()
                  Text(this.result.finalNode || this.result.adapter)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.outboundColor(this.result.finalNode || this.result.adapter))
                }
                .width('100%')

                if (this.result.chain && this.result.chain.length > 0) {
                  Column({ space: 4 }) {
                    Text('策略链路')
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                    Text(this.result.chain.join('  →  '))
                      .fontSize(13)
                      .fontColor($r('sys.color.font_primary'))
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }

                Column({ space: 4 }) {
                  Text('命中规则')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                  Text(this.result.ruleLine || `${this.result.ruleType},${this.result.rulePayload}`)
                    .fontSize(13)
                    .fontColor($r('sys.color.font_primary'))
                    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                    .width('100%')
                    .backgroundColor($r('app.color.settings_container_background'))
                    .borderRadius(10)
                    .onClick(() => {
                      Xb_Copy(this.result?.ruleLine || '');
                      Xb_ToastUtil.showToast({ message: '已复制命中规则', duration: 1500 });
                    })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)

                if (this.result.resolvedIp) {
                  Row() {
                    Text('规则阶段解析 IP')
                      .fontSize(12.5)
                      .fontColor($r('sys.color.font_secondary'))
                    Blank()
                    Text(this.result.resolvedIp)
                      .fontSize(12.5)
                      .fontColor($r('sys.color.font_primary'))
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding(16)
              .backgroundColor($r('app.color.container_background'))
              .borderRadius(BORDER_RADIUS_20)
            }
          }

          // 最近测试记录
          if (this.history.length > 0) {
            ListItem() {
              Column({ space: 8 }) {
                Text('最近测试')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_secondary'))
                  .padding({ left: 4 })

                ForEach(this.history, (item: CoreRuleMatchResult, idx: number) => {
                  Row({ space: 10 }) {
                    Column({ space: 2 }) {
                      Text(`${item.target}:${item.port} (${item.network.toUpperCase()})`)
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.font_primary'))
                      Text(item.ruleLine)
                        .fontSize(11.5)
                        .fontColor($r('sys.color.font_secondary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text(item.finalNode || item.adapter)
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.outboundColor(item.finalNode || item.adapter))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: 120 })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                  .backgroundColor($r('app.color.container_background'))
                  .borderRadius(16)
                  .onClick(() => {
                    this.targetInput = item.target;
                    this.portInput = `${item.port}`;
                    this.network = item.network === 'udp' ? 'udp' : 'tcp';
                    this.result = item;
                  })
                }, (item: CoreRuleMatchResult, idx: number) => `${item.target}_${item.port}_${item.network}_${idx}`)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
        }
        .width('100%')
        .height('100%')
        .edgeEffect(EdgeEffect.Spring)
        .contentEndOffset(CONTENT_END_OFFSET_150)
        .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
  }
}

export default RuleTestPage
