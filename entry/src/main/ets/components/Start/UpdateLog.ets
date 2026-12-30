import { Xb_GetResourceString, Xb_UpdateLog } from "xb_components"
import { PageMargin } from "../../common/breakpoint/BreakPoint"
import { LIST_ITEM_HEIGHT, TCItemProp } from "../../common/entity/Constants"
import { customAnimationUtil } from "../../common/utils/Animation"
import { AppState, UIConfig } from "../../entryability/AppState"
import TopBuilder from "../Settings/TopBuilder"

@Component
export struct UpdateLog {

  @State showGroup: boolean = true
  @State currentGroup: ResourceStr = ''
  @State showBackButton: boolean = false
  @State updateLog: TCItemProp[] = UpdateLogData
  // 欢迎页半模态窗口
  @Consume isShowWelcome: boolean
  @StorageLink('uiConfig') uiConfig: UIConfig = new UIConfig()
  @Consume('NavSettingsPathStack') SettingsPageInfos: NavPathStack
  // 宽度断点
  @StorageLink ('currentWidthBreakpoint') widthBp: WidthBreakpoint = 1
  // 高度断点
  @StorageLink ('currentHeightBreakpoint') heightBp: HeightBreakpoint = 0
  // 是否开启`Index`页面的前景模糊
  @Consume('isEnableIndexForegroundBlur') isEnableIndexForegroundBlur: boolean
  // 显示的是更新日志
  @StorageLink('ShowUpdateLog') showUpdateLog: boolean = false

  build() {
    NavDestination() {
      Column() {
        TopBuilder({
          title: $r('app.string.update_log'),
          showBackButton: this.showBackButton,
          pathStack: this.SettingsPageInfos
        })
        Xb_UpdateLog({
          logoImage: $r('app.media.background_white_large'),
          logoImageBg: $r("app.media.foreground_box_cat_large"),
          appNameImage: $r("app.media.clash_box_blue"),
          listItemGroupBgColor: $r('app.color.container_background'),
          versionName: `${AppState.versionName}(${AppState.versionCode})`,
          updateLog: UpdateLogData,
          alignRow: VerticalAlign.Bottom,
          marginTitle: 8,
          isBackPress: !this.showUpdateLog,
          isShowClose: false,
          needTopTitle: false,
          backPressColor: $r('app.color.back'),
          iconSize: 28,
          isShowAnimation: this.uiConfig.isAnimation,
          animationSpeed: this.uiConfig.animationSpeed,
          widthBp: this.widthBp,
          heightBp: this.heightBp,
          closeUse: () => {
            this.isShowWelcome = false
            this.isEnableIndexForegroundBlur = false
          }
        })
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .hideTitleBar(true)
    .hideBackButton(true)
    .hideToolBar(true)
    .backgroundColor($r('app.color.background'))
    .onBackPressed(() => {
      this.SettingsPageInfos.pop()
      return true
    })
  }

  aboutToAppear(): void {
    this.currentGroup = this.updateLog[0].title
  }

}

export const UpdateLogData: TCItemProp[] = [
  // 名称：版本号+时间
  {
    title: '2.4.0 2026.12.30',
    content: '* 修复并重做桌面小组件：保留精简的「当前节点（2×2）」与「代理总览（2×4）」两张卡片，支持桌面一键启停代理\n* 应用内更新弹窗新增「跳过此版本」，并在检查更新页新增「自动检查更新」开关\n* 代理页筛选栏新增「⚡ 选最快」一键切换最低延迟节点，以及「仅看可用」开关隐藏超时节点\n* 连接页与请求页支持一键将域名/IP 设为直连、代理或拦截并自动重载，同时新增「更多 → 分流规则」查看与域名命中排查\n* 配置页新增「从剪贴板快速导入」（免权限一键识别订阅链接）与长按「复制订阅链接」\n* 修复请求页搜索入口与定时器重复叠加问题，并清理一批旧版无用页面代码'
  },
  {
    title: '2.3.0 2026.12.30',
    content: '* 安装包体积大幅瘦身（约 131 MB 降至 80 MB），优化冷启动资源加载，不再覆盖手动更新的规则库\n* 精简一键测速：点击直接测全组延迟，逐个实时显示结果，降低并发减少批量误报超时，并精简节点长按菜单\n* 代理页搜索栏新增地区快捷筛选标签，方便快速查找节点\n* 优化「更多」页工具：资源页显示真实文件大小与时间，连接页支持搜索和点击复制，日志页新增级别筛选与点击复制'
  },
  {
    title: '2.2.2 2026.12.29',
    content: '* 修复部分订阅导入或更新失败、一直停留在旧节点缓存的问题\n* 修复编辑更换订阅链接或重新导入同一链接时未重新拉取节点的问题\n* 订阅拉取直连失败时支持自动走当前代理重试，并修复扫码导入时误删链接参数的问题'
  },
  {
    title: '2.2.1 2026.12.28',
    content: '* 新增「设置 → 关于 → 检查更新」页面，可直接查看新版本更新说明\n* 支持应用内一键下载新版未签名安装包到系统「下载」目录，下载完成后自动校验文件，并可一键分享去签名\n* 「关于」与「检查更新」页新增全版本累计下载量显示'
  },
  {
    title: '2.2.0 2026.12.26',
    content: '* 升级 Mihomo 内核至 v1.19.36（ohos.r45）：新增 NaiveProxy 出站/入站与 UoT、Sudoku v2 支持；修复双栈 Socket 下 IPv4 流量漏匹配 UID/PROCESS-NAME 规则、DoH 连接清理、h2mux padding 及 Trojan WS / SS 分享链接解析问题\n* 更新内置 MetaCubeX Geo 数据库（GeoIP.dat、GeoSite.dat、geoip.metadb、ASN.mmdb）至 2026-12-26 最新版，包体同时瘦身约 5 MB\n* 优化海外应用冷启动速度（如 ChatGPT 加载模型与发送按钮）：运行时代理侧 DNS 优先走隧道内 1.1.1.1 UDP（保留 DoH 兜底）以消除双重 TLS 握手延迟，默认开启 tcp-concurrent\n* 优化主页卡片布局与 IPPure 体验：补齐默认主页 2×2 对称排版并自动迁移旧默认布局（消除右下角空缺），增加孤立小卡片自动通栏兜底；修复主页上下滑动反复触发 IPPure 转圈重测的 Bug\n* 代理页新增节点搜索栏：支持按节点名称或协议类型实时筛选（支持空格多关键词），同时适配标签页与列表两种分组视图并显示实时匹配计数\n* 升级「运行诊断」页面：新增一键复制脱敏诊断摘要、底层物理网卡与注入 DNS 实时显示、TUN / Fake-IP / DNS 自检告警，以及一键海外平台连通性体检\n* 增强网络防呆保护与四语种文案清理：自动过滤 IPv4/IPv6 TUN DNS 自环与回环地址，检测 TUN 与 fake-ip-range 冲突；修复脱敏正则键名替换异常；清理残留旧账号文案并新增一键回归检查脚本'
  },
  {
    title: '2.1.0 2026.12.13',
    content: '* 升级 Mihomo 内核至 v1.19.35（ohos.r44）并更新配套 gVisor，修复 DoH 拨号堆积、切网 DNS 单飞复用、sing-mux 半关闭及 DIRECT UDP 自环问题\n* 适配鸿蒙 7（API 26）系统原生沉浸光感悬浮底栏（Tabs.barFloatingStyle），API 17–25 低版本自动平滑回退；右下角代理开关仅在主页展示，避免与配置/代理页悬浮键冲突\n* 重构配置卡片与添加/编辑配置页面 UI，移除账号服务商登录及衍生轮询逻辑，移除配置卡片“尚未获取套餐额度”占位提示\n* 修复一键测速完成后误显“旧版测速结果，请重测”与双列卡片延迟被挤掉的 Bug；精简测速弹窗、进度胶囊防溢出并支持随时点击停止、自动跳过订阅信息占位节点\n* 接入系统 DNS 注入与连接池重置：切网（Wi-Fi/5G）与切换代理节点时自动刷新 DNS 并重置 DoH 长连接，改善海外访问偶发断流\n* 同步更新用户协议、隐私声明与关于页面维护者与仓库信息（BaiLe / ykandbl）'
  },
  {
    title: '2.0.0 2026.09.24',
    content:'* 修复 VPN 启动、停止、快速重启和后台恢复时的连接中断问题\n* 修复消息偶发卡在“正在发送”、核心待重载、冷启动卡住和节点无法切换问题\n* 修复订阅自动更新反复重试、频繁重载配置的问题\n* 修复前后台切换后长连接反复重连的问题\n* 修复部分订阅导入失败、格式不兼容和配置更新失败后不可用的问题\n* 修复节点测速耗时过长、进度数字跳动和切换页面后状态错乱的问题\n* 改善移动网络、安卓兼容应用、Telegram 和 ChatGPT 的连接稳定性\n* 修复配置编辑页面底部内容被遮挡等界面问题'
  },
  {
    title: '1.7.4 2026.1.18',
    content:'MiHoMo核心部分：\n* 更新核心为最新 \n* 支持本地网卡注入（需API22） \n 配置修复：\n* 修复配置文件编辑功能保存数据错误问题 \n* 优化YAML解析性能 \n* 优化代理页节点列表过多掉帧问题 \n* 支持大于5M的配置文件下载，最大100M \n访问控制部分：\n* 访问控制新增在线搜索功能 \n* 修复访问控制全选后失效问题 \n* 访问控制勾选应用置顶显示 \n* 访问控制添加本地图标显示 \n* 访问控制黑名单限制勾选64个，白名单限制勾选62个(因为系统BUG) \n其他部分：\n* 其他体验bug修复'
  },
  {
    title: '1.7.2 2025.12.27',
    content: '* 新增适人握持功能 \n* 新增主页卡片自定义排序功能 \n* 新增配置自定义排序功能 \n* 新增收藏节点一键删除功能 \n* 重构应用持久化数据 \n* 修改配置项单击不刷新（双击刷新） \n* 优化部分界面显示效果 \n* 修复主页IP大卡片IP自动刷新功能失效问题 \n* 优化访问控制功能（黑白名单可以设置勾选不同的应用） \n* 其他体验BUG修复'
  },
  {
    title: '1.7.1 2025.12.12',
    content: '* 修复5.1系统上主页开关消失问题 \n* 修复英文状态下网速曲线UI问题'
  },
  {
    title: '1.7.0 2025.12.03',
    content: '* 如果启动后ip地址显示在国内可以多尝试几次刷新或者重新开关启动按钮 \n* 暂时禁用小组件卡片功能，等待官方修复VPN问题后开放 \n* 更新部分UI（导航栏样式可选悬浮或普通）\n* 新增配置分享二维码功能（不支持本地配置） \n* PC端小猫咪接入状态栏 \n* 新增虚拟ip地址功能（解决部分用户ip冲突问题） \n* 新增配置导出功能 \n* 新增配置文本编辑功能 \n* 新增支持一次性配置链接 \n* 修复配置自动更新功能失效问题 \n* 修复自动获取配置名错误问题 \n* 修复首页ip地址无法获取ipv6地址问题 \n* 修复首页网速图表无法正常显示流量曲线 \n* 更换新的webdav库 \n* 其他体验bug修复'
  },
  {
    title: '1.6.6 2025.10.07',
    content: '*优化模拟下载逻辑 \n* 新增配置碰一碰传输 \n* 新增计算任务（目前只支持平板和PC） \n* 修复6.0.0.107升级后导致出境易和卓易通内应用无法代理问题 \n* 其他体验bug修复'
  },
  {
    title: '1.6.5 2025.09.20',
    content: '* 新增扫码导入配置功能（6.0系统支持更多二维码识别） \n* 新增更新日志显示功能 \n* 新增备份恢复功能 \n* 新增ClashBox小组件卡片功能（卡片在无后台的情况下启动可能失效，等待后续更新） \n* 新增请求列表支持清空操作 \n* 修复覆写-DNS-域名服务器添加内容失效问题（覆盖升级后请到覆写功能里面点击重置覆写设置） \n* 优化延迟排序测速自动排序功能 \n* 修复内核初始化问题 \n* 更改内核前台模式与后台模拟定位为默认功能，保持连接稳定 \n* 访问控制白名单新增内置出境服务 \n* 修复主页收藏卡片显示异常 \n* 其它体验bug修复'
  },
  {
    title: '1.6.0 2025.08.28',
    content: '* 更新内核适配更多协议与修复部分协议相关问题 \n* 修复测速后刷新（提交来自ErBWs） \n* 访问控制新增通过华为市场分享应用到clashbox快速获取包名 \n* 修复了后台过久卡顿的问题 \n* 修复IP显示比较慢的问题 \n* 修复常驻通知没有关闭声音震动一直提示问题 \n* 尝试优化模拟定位功耗问题 \n* 后台运行新增模拟下载功能，(开启模拟下载功能后一定要重启clashbox应用，模拟下载通知不能手动删除，会导致模拟下载功能失效，如果嫌弃开启模拟下载后通知过多可以去clashbox设置里面关闭常驻通知和常驻状态栏功能) \n* 修复并完善tab触发机制和消失问题 \n* 尝试修复配置分组名导致的闪退和其它配置可能引发的问题 \n* 其它体验bug修复'
  },
]
