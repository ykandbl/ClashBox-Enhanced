import { CoreJsOverrideTestResult } from 'proxy_core';
import { Xb_ToastUtil } from 'xb_components';
import {
  BORDER_RADIUS_20,
  CONTENT_END_OFFSET_150,
  TAB_CONTENT_TITLE_HEIGHT
} from '../../common/entity/Constants';
import { PageMargin } from '../../common/breakpoint/BreakPoint';
import { AppConfig } from '../../entryability/AppState';
import ClashViewModel from '../../entryability/ClashViewModel';
import { MoreTop } from './MoreTopBuilder';

@Builder
export function JsOverrideBuilder(name: string, param: Object) {
  JsOverridePage()
}

const DEFAULT_JS_OVERRIDE_TEMPLATE: string = `// 兼容 Clash Verge / Mihomo Party 的 main(config) 覆写脚本
// 提示：脚本在内核沙箱中运行，超时上限 1.5 秒，异常会自动回退原配置
function main(config, profileName) {
  console.log("Applying JS override for:", profileName);
  if (!Array.isArray(config.rules)) {
    config.rules = [];
  }
  // 示例：把自定义域名置顶走直连或指定策略组
  // config.rules.unshift("DOMAIN-SUFFIX,example.com,DIRECT");
  return config;
}
`;

@Component
struct JsOverridePage {
  @Consume('icon_emphasize') icon_emphasize: ResourceColor;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageLink('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1;
  @StorageLink('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0;
  @StorageLink('appConfig') appConfig: AppConfig = new AppConfig();

  @State enabledScript: boolean = false;
  @State scriptText: string = DEFAULT_JS_OVERRIDE_TEMPLATE;
  @State lastError: string = '';
  @State saving: boolean = false;
  @State testing: boolean = false;
  @State testResult?: CoreJsOverrideTestResult = undefined;
  @State showPreview: boolean = false;

  aboutToAppear(): void {
    void this.loadState();
  }

  private async loadState(): Promise<void> {
    try {
      const state = await ClashViewModel.getJsOverride();
      this.enabledScript = state.enabled === true;
      this.scriptText = state.script && state.script.trim() ? state.script : DEFAULT_JS_OVERRIDE_TEMPLATE;
      this.lastError = state.lastError ?? '';
    } catch (_) {
    }
  }

  private async runDryTest(): Promise<void> {
    if (this.testing) return;
    this.testing = true;
    try {
      const profileId = this.appConfig.currentProfileId ?? '';
      this.testResult = await ClashViewModel.testJsOverride(profileId, this.scriptText);
      if (this.testResult.ok) {
        Xb_ToastUtil.showToast({
          message: `测试通过：${this.testResult.proxyCount} 个节点，${this.testResult.ruleCount} 条规则`,
          duration: 2000
        });
      } else {
        Xb_ToastUtil.showToast({
          message: this.testResult.error || '脚本测试失败',
          duration: 2600
        });
      }
    } catch (_) {
      Xb_ToastUtil.showToast({ message: '核心未就绪，请先启动核心后再试', duration: 2000 });
    } finally {
      this.testing = false;
    }
  }

  private async saveAndApply(): Promise<void> {
    if (this.saving) return;
    this.saving = true;
    try {
      const err = await ClashViewModel.setJsOverride(this.enabledScript, this.scriptText);
      if (err) {
        this.lastError = err;
        Xb_ToastUtil.showToast({ message: `保存失败：${err}`, duration: 2800 });
        return;
      }
      this.lastError = '';
      if (this.appConfig.currentProfileId) {
        await ClashViewModel.loadConfig(false, 'JsOverrideSave');
      }
      Xb_ToastUtil.showToast({
        message: this.enabledScript ? 'JS 覆写脚本已保存并应用' : '已保存（当前未启用）',
        duration: 2000
      });
    } catch (e) {
      Xb_ToastUtil.showToast({ message: `应用失败：${(e as Error)?.message ?? e}`, duration: 2400 });
    } finally {
      this.saving = false;
    }
  }

  build() {
    NavDestination() {
      Stack() {
        MoreTop({
          title: 'JS 覆写脚本'
        })

        List({ space: 12 }) {
          ListItem() {
            Row().height(TAB_CONTENT_TITLE_HEIGHT + (this.widthBp < 2 ? this.topRectHeight : 0) + 2)
          }

          // 开关与说明卡片
          ListItem() {
            Column({ space: 10 }) {
              Row({ space: 12 }) {
                Column({ space: 3 }) {
                  Text('启用全局 JS 覆写脚本')
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text('在加载订阅配置前运行 main(config) 动态修改节点、策略组或规则')
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.enabledScript })
                  .selectedColor(this.icon_emphasize)
                  .onChange((val: boolean) => {
                    this.enabledScript = val;
                  })
              }
              .width('100%')

              if (this.lastError) {
                Text(`上次执行错误：${this.lastError}`)
                  .fontSize(12)
                  .fontColor('#E84040')
                  .width('100%')
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
          }

          // 脚本编辑区
          ListItem() {
            Column({ space: 10 }) {
              Row() {
                Text('脚本正文 (JavaScript)')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Blank()
                Text('恢复示例模板')
                  .fontSize(12.5)
                  .fontColor(this.icon_emphasize)
                  .onClick(() => {
                    this.scriptText = DEFAULT_JS_OVERRIDE_TEMPLATE;
                    Xb_ToastUtil.showToast({ message: '已恢复示例脚本', duration: 1500 });
                  })
              }
              .width('100%')

              TextArea({ text: this.scriptText, placeholder: 'function main(config) { return config; }' })
                .width('100%')
                .height(240)
                .fontSize(12.5)
                .backgroundColor($r('app.color.settings_container_background'))
                .borderRadius(12)
                .onChange((val: string) => {
                  this.scriptText = val;
                })

              Row({ space: 10 }) {
                Button(this.testing ? '试运行中…' : '试运行并预览')
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(13.5)
                  .fontColor(this.icon_emphasize)
                  .backgroundColor($r('app.color.settings_container_background'))
                  .enabled(!this.testing)
                  .onClick(() => {
                    void this.runDryTest();
                  })

                Button(this.saving ? '应用中…' : '保存并应用')
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(13.5)
                  .fontColor(Color.White)
                  .backgroundColor(this.icon_emphasize)
                  .enabled(!this.saving)
                  .onClick(() => {
                    void this.saveAndApply();
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.container_background'))
            .borderRadius(BORDER_RADIUS_20)
          }

          // 试运行输出与覆写后 YAML 预览
          if (this.testResult) {
            ListItem() {
              Column({ space: 8 }) {
                Row() {
                  Text(this.testResult.ok ? '试运行成功' : '试运行失败')
                    .fontSize(14.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.testResult.ok ? '#20A464' : '#E84040')
                  Blank()
                  if (this.testResult.ok) {
                    Text(`节点 ${this.testResult.proxyCount} · 规则 ${this.testResult.ruleCount}`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                  }
                }
                .width('100%')

                if (this.testResult.error) {
                  Text(this.testResult.error)
                    .fontSize(12)
                    .fontColor('#E84040')
                    .width('100%')
                }

                if (this.testResult.logs && this.testResult.logs.length > 0) {
                  Column({ space: 4 }) {
                    Text('console 输出')
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                    Text(this.testResult.logs.join('\n'))
                      .fontSize(11.5)
                      .fontColor($r('sys.color.font_primary'))
                      .padding(10)
                      .width('100%')
                      .backgroundColor($r('app.color.settings_container_background'))
                      .borderRadius(10)
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }

                if (this.testResult.ok && this.testResult.previewYaml) {
                  Text(this.showPreview ? '收起覆写后 YAML 预览 ▲' : '展开覆写后 YAML 预览 ▼')
                    .fontSize(12.5)
                    .fontColor(this.icon_emphasize)
                    .onClick(() => {
                      this.showPreview = !this.showPreview;
                    })
                  if (this.showPreview) {
                    Text(this.testResult.previewYaml)
                      .fontSize(11)
                      .fontColor($r('sys.color.font_secondary'))
                      .padding(10)
                      .width('100%')
                      .backgroundColor($r('app.color.settings_container_background'))
                      .borderRadius(10)
                  }
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(16)
              .backgroundColor($r('app.color.container_background'))
              .borderRadius(BORDER_RADIUS_20)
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

export default JsOverridePage
