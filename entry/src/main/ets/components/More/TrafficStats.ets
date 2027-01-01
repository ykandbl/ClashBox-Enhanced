import {
  CoreTrafficRankItem,
  CoreTrafficSeriesPoint,
  CoreTrafficStatsReport
} from 'proxy_core';
import { Xb_ToastUtil } from 'xb_components';
import {
  BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
  TAB_CONTENT_TITLE_HEIGHT
} from '../../common/entity/Constants';
import { PageMargin } from '../../common/breakpoint/BreakPoint';
import ClashViewModel from '../../entryability/ClashViewModel';
import { MoreTop } from './MoreTopBuilder';

@Builder
export function TrafficStatsBuilder(name: string, param: Object) {
  TrafficStatsPage()
}

interface RangeTabItem {
  days: number;
  label: string;
}

const RANGE_TABS: RangeTabItem[] = [
  { days: 1, label: '今日' },
  { days: 7, label: '近 7 天' },
  { days: 30, label: '近 30 天' }
];

function formatBytesHuman(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let idx = 0;
  let value = bytes;
  while (value >= 1024 && idx < units.length - 1) {
    value /= 1024;
    idx++;
  }
  return idx === 0 ? `${Math.round(value)} B` : `${value.toFixed(value >= 100 ? 0 : 1)} ${units[idx]}`;
}

@Component
struct TrafficStatsPage {
  @Consume('icon_emphasize') icon_emphasize: ResourceColor;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1;
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0;

  @State selectedDays: number = 1;
  @State rankMode: 'domains' | 'outbounds' = 'domains';
  @State loading: boolean = false;
  @State report: CoreTrafficStatsReport = {
    rangeDays: 1,
    totalUp: 0,
    totalDown: 0,
    series: [],
    topOutbounds: [],
    topDomains: []
  };

  aboutToAppear(): void {
    void this.loadStats();
  }

  private async loadStats(): Promise<void> {
    this.loading = true;
    try {
      this.report = await ClashViewModel.queryTrafficStats(this.selectedDays);
    } catch (_) {
      Xb_ToastUtil.showToast({ message: '暂未获取到流量统计，请确认核心已启动', duration: 2000 });
    } finally {
      this.loading = false;
    }
  }

  private async clearStats(): Promise<void> {
    try {
      await ClashViewModel.clearTrafficStats();
      await this.loadStats();
      Xb_ToastUtil.showToast({ message: '已清空历史流量统计', duration: 1800 });
    } catch (_) {
      Xb_ToastUtil.showToast({ message: '清空失败', duration: 1800 });
    }
  }

  private maxSeriesBytes(): number {
    let peak = 1;
    for (let i = 0; i < this.report.series.length; i++) {
      const total = this.report.series[i].up + this.report.series[i].down;
      if (total > peak) peak = total;
    }
    return peak;
  }

  private activeRankList(): CoreTrafficRankItem[] {
    return this.rankMode === 'domains' ? (this.report.topDomains ?? []) : (this.report.topOutbounds ?? []);
  }

  private maxRankBytes(): number {
    const list = this.activeRankList();
    if (list.length === 0) return 1;
    return Math.max(1, list[0].up + list[0].down);
  }

  private barHeight(pt: CoreTrafficSeriesPoint): number {
    const total = pt.up + pt.down;
    if (total <= 0) return 4;
    return Math.max(6, Math.round((total / this.maxSeriesBytes()) * 96));
  }

  private shouldShowBarLabel(index: number): boolean {
    const len = this.report.series.length;
    if (len <= 7) return true;
    if (len <= 24) return index === 0 || index === 6 || index === 12 || index === 18 || index === 23;
    return index === 0 || index === 7 || index === 14 || index === 21 || index === len - 1;
  }

  build() {
    NavDestination() {
      Stack() {
        MoreTop({
          title: '流量统计',
          icon1: $r('sys.symbol.trash'),
          icon2: $r('sys.symbol.arrow_clockwise'),
          onClick1: () => {
            void this.clearStats();
          },
          onClick2: () => {
            void this.loadStats();
          }
        })

        List({ space: 12 }) {
          ListItem() {
            Row().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 2)
          }

          // 时间维度切换 + 总览卡片
          ListItem() {
            Column({ space: 14 }) {
              Row({ space: 8 }) {
                ForEach(RANGE_TABS, (tab: RangeTabItem) => {
                  Text(tab.label)
                    .fontSize(13)
                    .fontWeight(this.selectedDays === tab.days ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.selectedDays === tab.days ? Color.White : $r('sys.color.font_secondary'))
                    .backgroundColor(this.selectedDays === tab.days
                      ? this.icon_emphasize
                      : $r('app.color.settings_container_background'))
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(14)
                    .onClick(() => {
                      if (this.selectedDays !== tab.days) {
                        this.selectedDays = tab.days;
                        void this.loadStats();
                      }
                    })
                }, (tab: RangeTabItem) => `${tab.days}`)
                Blank()
                if (this.loading) {
                  Text('更新中…')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                }
              }
              .width('100%')

              Row({ space: 12 }) {
                Column({ space: 4 }) {
                  Text('合计流量')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                  Text(formatBytesHuman(this.report.totalUp + this.report.totalDown))
                    .fontSize(22)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('sys.color.font_primary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Column({ space: 4 }) {
                  Text('↑ 上传')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                  Text(formatBytesHuman(this.report.totalUp))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#20A464')
                }
                .alignItems(HorizontalAlign.End)

                Column({ space: 4 }) {
                  Text('↓ 下载')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                  Text(formatBytesHuman(this.report.totalDown))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.icon_emphasize)
                }
                .alignItems(HorizontalAlign.End)
              }
              .width('100%')

              // 简洁柱状趋势图
              if (this.report.series.length > 0) {
                Column({ space: 6 }) {
                  Row({ space: this.report.series.length > 12 ? 2 : 6 }) {
                    ForEach(this.report.series, (pt: CoreTrafficSeriesPoint, idx: number) => {
                      Column() {
                        Blank()
                        Column()
                          .width('100%')
                          .height(this.barHeight(pt))
                          .borderRadius(4)
                          .backgroundColor((pt.up + pt.down) > 0
                            ? this.icon_emphasize
                            : $r('app.color.settings_container_background'))
                      }
                      .layoutWeight(1)
                      .height(100)
                    }, (pt: CoreTrafficSeriesPoint, idx: number) => `${this.selectedDays}_${pt.label}_${idx}`)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Bottom)

                  Row() {
                    ForEach(this.report.series, (pt: CoreTrafficSeriesPoint, idx: number) => {
                      Text(this.shouldShowBarLabel(idx) ? pt.label.replace(':00', '时') : '')
                        .fontSize(10)
                        .fontColor($r('sys.color.font_tertiary'))
                        .textAlign(TextAlign.Center)
                        .layoutWeight(1)
                        .maxLines(1)
                    }, (pt: CoreTrafficSeriesPoint, idx: number) => `lbl_${this.selectedDays}_${idx}`)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({ top: 4 })
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
          }

          // 排行切换（按域名 / 按出站节点）
          ListItem() {
            Column({ space: 12 }) {
              Row({ space: 8 }) {
                Text('域名排行')
                  .fontSize(13)
                  .fontWeight(this.rankMode === 'domains' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.rankMode === 'domains' ? Color.White : $r('sys.color.font_secondary'))
                  .backgroundColor(this.rankMode === 'domains'
                    ? this.icon_emphasize
                    : $r('app.color.settings_container_background'))
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .onClick(() => { this.rankMode = 'domains'; })

                Text('出站节点排行')
                  .fontSize(13)
                  .fontWeight(this.rankMode === 'outbounds' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.rankMode === 'outbounds' ? Color.White : $r('sys.color.font_secondary'))
                  .backgroundColor(this.rankMode === 'outbounds'
                    ? this.icon_emphasize
                    : $r('app.color.settings_container_background'))
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .onClick(() => { this.rankMode = 'outbounds'; })

                Blank()
                Text(`共 ${this.activeRankList().length} 项`)
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')

              if (this.activeRankList().length === 0) {
                Text('暂无该时间段内的流量记录（开启代理产生流量后约 15 秒更新）')
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                  .padding({ top: 16, bottom: 16 })
                  .width('100%')
                  .textAlign(TextAlign.Center)
              } else {
                ForEach(this.activeRankList(), (item: CoreTrafficRankItem, idx: number) => {
                  Column({ space: 5 }) {
                    Row({ space: 8 }) {
                      Text(`${idx + 1}. ${item.name}`)
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.font_primary'))
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(formatBytesHuman(item.up + item.down))
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.icon_emphasize)
                    }
                    .width('100%')

                    Row({ space: 8 }) {
                      Progress({
                        value: Math.max(1, item.up + item.down),
                        total: this.maxRankBytes(),
                        type: ProgressType.Linear
                      })
                        .color(this.icon_emphasize)
                        .backgroundColor($r('app.color.settings_container_background'))
                        .layoutWeight(1)
                        .height(5)

                      Text(`↑${formatBytesHuman(item.up)} · ↓${formatBytesHuman(item.down)}`)
                        .fontSize(11)
                        .fontColor($r('sys.color.font_tertiary'))
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding({ top: 4, bottom: 4 })
                }, (item: CoreTrafficRankItem, idx: number) => `${this.rankMode}_${item.name}_${idx}`)
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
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

export default TrafficStatsPage
