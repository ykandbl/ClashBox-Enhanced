import { ClashConfig } from 'proxy_core';
import { Xb_ToastUtil } from 'xb_components';
import {
  BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
  TAB_CONTENT_TITLE_HEIGHT
} from '../../common/entity/Constants';
import { PageMargin } from '../../common/breakpoint/BreakPoint';
import { AppConfig } from '../../entryability/AppState';
import ClashViewModel from '../../entryability/ClashViewModel';
import {
  probeAllServices,
  probeSingleService,
  SERVICE_UNLOCK_TARGETS,
  ServiceCategory,
  ServiceUnlockResult,
  ServiceUnlockTarget,
  UnlockStatus
} from '../../common/utils/ServiceUnlockService';
import { MoreTop } from './MoreTopBuilder';

@Builder
export function ServiceUnlockBuilder(name: string, param: Object) {
  ServiceUnlockPage()
}

interface CategoryFilterOption {
  key: 'all' | ServiceCategory;
  label: string;
}

const CATEGORY_OPTIONS: CategoryFilterOption[] = [
  { key: 'all', label: '全部' },
  { key: 'ai', label: 'AI 服务' },
  { key: 'streaming', label: '流媒体' },
  { key: 'common', label: '基础连通' }
];

@Component
struct ServiceUnlockPage {
  @Consume('icon_emphasize') icon_emphasize: ResourceColor;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1;
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0;
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig();
  @StorageLink('clashConfig') clashConfig: ClashConfig = new ClashConfig();

  @State selectedCategory: 'all' | ServiceCategory = 'all';
  @State testing: boolean = false;
  @State results: Record<string, ServiceUnlockResult> = {};
  @State revision: number = 0;
  private runToken: number = 0;

  aboutToDisappear(): void {
    this.runToken++;
    this.testing = false;
  }

  private mixedPort(): number {
    return Number(this.clashConfig?.['mixed-port'] ?? 7890);
  }

  private useProxy(): boolean {
    return ClashViewModel.vpnStarted;
  }

  private filteredTargets(): ServiceUnlockTarget[] {
    if (this.selectedCategory === 'all') return SERVICE_UNLOCK_TARGETS;
    return SERVICE_UNLOCK_TARGETS.filter((item: ServiceUnlockTarget) => item.category === this.selectedCategory);
  }

  private getResult(id: string): ServiceUnlockResult | undefined {
    return this.results[id];
  }

  private setResult(result: ServiceUnlockResult): void {
    const next: Record<string, ServiceUnlockResult> = {};
    const keys = Object.keys(this.results);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.results[keys[i]];
    }
    next[result.id] = result;
    this.results = next;
    this.revision++;
  }

  private countByStatus(status: UnlockStatus): number {
    let count = 0;
    const targets = this.filteredTargets();
    for (let i = 0; i < targets.length; i++) {
      if (this.results[targets[i].id]?.status === status) count++;
    }
    return count;
  }

  private async runAllTests(): Promise<void> {
    if (this.testing) {
      this.runToken++;
      this.testing = false;
      return;
    }
    const token = ++this.runToken;
    this.testing = true;
    const targets = this.filteredTargets();
    for (let i = 0; i < targets.length; i++) {
      this.setResult({
        id: targets[i].id,
        status: 'testing',
        region: '',
        detail: '检测中…',
        latencyMs: 0,
        checkedAt: 0
      });
    }
    try {
      await probeAllServices(
        targets,
        this.useProxy(),
        this.mixedPort(),
        () => this.runToken !== token,
        (res: ServiceUnlockResult) => {
          this.setResult(res);
        }
      );
    } finally {
      if (this.runToken === token) {
        this.testing = false;
      }
    }
  }

  private async retestSingle(target: ServiceUnlockTarget): Promise<void> {
    const token = this.runToken;
    this.setResult({
      id: target.id,
      status: 'testing',
      region: '',
      detail: '检测中…',
      latencyMs: 0,
      checkedAt: 0
    });
    const res = await probeSingleService(target.id, this.useProxy(), this.mixedPort());
    if (this.runToken === token) {
      this.setResult(res);
    }
  }

  private badgeText(res?: ServiceUnlockResult): string {
    if (!res || res.status === 'idle') return '未检测';
    if (res.status === 'testing') return '检测中';
    if (res.status === 'unlocked') return res.region ? `已解锁 · ${res.region}` : '已解锁';
    if (res.status === 'restricted') return '部分受限';
    if (res.status === 'blocked') return '不支持';
    if (res.status === 'timeout') return '超时';
    return '不可达';
  }

  private badgeColor(res?: ServiceUnlockResult): ResourceColor {
    if (!res || res.status === 'idle') return $r('sys.color.font_secondary');
    if (res.status === 'testing') return this.icon_emphasize;
    if (res.status === 'unlocked') return '#20A464';
    if (res.status === 'restricted') return '#D9822B';
    return '#E84040';
  }

  private badgeBg(res?: ServiceUnlockResult): ResourceColor {
    if (!res || res.status === 'idle') return $r('app.color.settings_container_background');
    if (res.status === 'testing') return '#160A59F7';
    if (res.status === 'unlocked') return '#1820A464';
    if (res.status === 'restricted') return '#1AD9822B';
    return '#18E84040';
  }

  build() {
    NavDestination() {
      Stack() {
        MoreTop({
          title: '流媒体与 AI 解锁',
          icon1: this.testing ? $r('sys.symbol.xmark') : $r('sys.symbol.arrow_clockwise'),
          onClick1: () => {
            void this.runAllTests();
          }
        })

        Column({ space: 10 }) {
          Blank().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 4)

          // 顶部状态与一键检测卡片
          Column({ space: 10 }) {
            Row({ space: 8 }) {
              Column({ space: 3 }) {
                Text(this.useProxy()
                  ? `当前经由代理检测${this.appConfig.currentProxyName ? ` · ${this.appConfig.currentProxyName}` : ''}`
                  : '当前未开启 VPN（将直连检测本机网络）')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`已解锁 ${this.countByStatus('unlocked')} · 受限 ${this.countByStatus('restricted')} · 点击单项可单独重测`)
                  .fontSize(12)
                  .fontColor($r('sys.color.font_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button(this.testing ? '停止' : '一键检测')
                .height(34)
                .fontSize(13)
                .fontColor(Color.White)
                .backgroundColor(this.testing ? '#E84040' : this.icon_emphasize)
                .onClick(() => {
                  void this.runAllTests();
                })
            }
            .width('100%')

            Row({ space: 6 }) {
              ForEach(CATEGORY_OPTIONS, (opt: CategoryFilterOption) => {
                Text(opt.label)
                  .fontSize(12.5)
                  .fontWeight(this.selectedCategory === opt.key ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedCategory === opt.key ? Color.White : $r('sys.color.font_secondary'))
                  .backgroundColor(this.selectedCategory === opt.key
                    ? this.icon_emphasize
                    : $r('app.color.settings_container_background'))
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(14)
                  .onClick(() => {
                    this.selectedCategory = opt.key;
                  })
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.container_background'))
          .borderRadius(BORDER_RADIUS_20)

          // 服务列表（宽屏/折叠屏展开自动双列）
          List({ space: 10 }) {
            ForEach(this.filteredTargets(), (target: ServiceUnlockTarget) => {
              ListItem() {
                Row({ space: 12 }) {
                  Column({ space: 3 }) {
                    Text(target.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                    Text(this.getResult(target.id)?.detail || target.desc)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Column({ space: 3 }) {
                    Text(this.badgeText(this.getResult(target.id)))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.badgeColor(this.getResult(target.id)))
                      .backgroundColor(this.badgeBg(this.getResult(target.id)))
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .borderRadius(10)
                    if ((this.getResult(target.id)?.latencyMs ?? 0) > 0 &&
                      this.getResult(target.id)?.status !== 'testing') {
                      Text(`${this.getResult(target.id)?.latencyMs} ms`)
                        .fontSize(11)
                        .fontColor($r('sys.color.font_tertiary'))
                    }
                  }
                  .alignItems(HorizontalAlign.End)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 13, bottom: 13 })
                .backgroundColor($r('app.color.container_background'))
                .borderRadius(BORDER_RADIUS_20)
                .onClick(() => {
                  if (this.getResult(target.id)?.status === 'testing') return;
                  void this.retestSingle(target);
                })
              }
            }, (target: ServiceUnlockTarget) => `${target.id}_${this.revision}`)
          }
          .lanes(this.widthBp >= 2 ? 2 : 1, 10)
          .width('100%')
          .layoutWeight(1)
          .edgeEffect(EdgeEffect.Spring)
          .contentEndOffset(CONTENT_END_OFFSET_150)
        }
        .width('100%')
        .height('100%')
        .padding({ left: PageMargin(this.widthBp, this.heightBp), right: PageMargin(this.widthBp, this.heightBp) })
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.background'))
  }
}

export default ServiceUnlockPage
