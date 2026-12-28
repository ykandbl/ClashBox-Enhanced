# ClashBox 版本历史

## 2.2.1 · 2026-12-28 · BaiLe 维护分支

- 新增「设置 → 关于 → 检查更新」页面，可直接查看版本更新说明。
- 支持在应用内一键下载未签名安装包到系统「下载」目录，下载完成后自动校验文件，并可一键分享去签名。
- 「关于」与「检查更新」页新增全版本累计下载量显示。

## 2.2.0 · 2026-12-26 · BaiLe 维护分支

- 升级 Mihomo 核心至 `v1.19.36-ohos.r45`（`d3dadabf`）：新增 NaiveProxy 出站/入站与 UoT、Sudoku v2 支持；合入上游双栈 Socket 下 IPv4 流量漏匹配 `UID/PROCESS-NAME` 规则修复（`#3497`）、DoH `httputils.CloseTransport` 统一清理、`h2mux` 未初始化 padding 修复与 Trojan WS / 旧版 SS 链接解析修复。
- 更新内置 MetaCubeX Geo 数据库（`GeoIP.dat`、`GeoSite.dat`、`geoip.metadb`、`ASN.mmdb`）至 2026-12-26 最新版（较旧版瘦身约 5 MB）。
- 优化海外应用（如 ChatGPT）冷启动加载速度：运行时代理侧 DNS 优先经已加密代理隧道直发 `1.1.1.1` UDP DNS 并保留 DoH 兜底（消除冷启动双重 TLS+HTTP/2 握手风暴），同时默认开启 `tcp-concurrent`。
- 优化主页卡片布局与 IPPure 卡片体验：默认主页补齐「当前配置」与「当前节点」成对排版（并自动迁移未自定义的旧默认布局），同时为手机双列模式增加孤立小卡片自动通栏兜底，彻底消除右下角空缺；修复主页上下滑动时 `onVisibleAreaChange` 反复清空并重测 IPPure 的问题（保留手动点击刷新、启停 VPN、切换节点与切网时的强制刷新）。
- 代理页新增节点搜索与筛选栏：顶栏点击放大镜展开/收起，支持按节点名称或协议类型实时多关键词过滤（同时支持标签页与列表视图），并展示当前分组实时匹配数量与空状态提示。
- 升级「设置 → 运行诊断」：新增「复制诊断摘要」一键复制到剪贴板、底层物理网卡与注入 DNS 状态展示、TUN / Fake-IP / DNS 冲突自检告警，以及内置「一键连通性体检」（并发检测 ChatGPT / Gemini / Grok / X / Telegram 并纳入脱敏报告）。
- 增强网络防呆保护与单测覆盖（`NetworkSafeguardUtil`）：统一过滤 IPv4/IPv6 TUN DNS 自环与回环地址，检测 TUN 与 `fake-ip-range` CIDR 重叠及 Fake-IP 缺少内置 DNS 场景；修复 `RuntimeDiagnosticsService` 敏感键名脱敏正则的非捕获组缺陷。
- 清理全部 4 种语言资源中数据管理与备份提示残留的旧第三方账号文案，并新增 `scripts/run-all-checks.sh` 一键运行全部 7 套回归测试与公开快照安全审计。

## 2.1.0 · 2026-12-13 · BaiLe 维护分支

- 升级 Mihomo 核心至 `v1.19.35-ohos.r44` 及配套 gVisor（`e2cbcd6`），保留鸿蒙验证的 gVisor/Mixed 栈保护，合入上游 DoH 超时收敛、切网 DNS `ResetConnection` 单飞重置、`sing-mux` 半关闭与 DIRECT UDP 自环修复。
- 完整接通 ArkTS → Go 的 `UpdateSystemDns` 链路：在冷启动、Wi-Fi/5G 切网和代理节点切换时注入真实物理网卡 DNS 并重置 DoH/DNS 连接池，减少连上代理后海外站点与 AI 应用偶发断流。
- 优化物理网卡识别（自动跳过 `vpn-tun`/`BEARER_VPN` 回退扫描物理接口）与 `SetInterfaces` 多地址/前缀长度保留，并修复 `FlClashVpnService` 忽略 `dnsServerAddress` 的问题。
- 为 `ProcessBridge` 引入 UID→包名 TTL 缓存与一次性 channel 唤醒，消除每条连接的 `20ms` 轮询，降低 `:vpn` ArkTS 主线程竞争，真机 286+ 次并发 `protect(fd)` 零超时。
- 适配 HarmonyOS 7（API 26）系统级「沉浸光感」：在 `module.json5` 启用 `ohos.arkui.UIMaterial.state`，为竖屏悬浮底栏接入原生 `Tabs.barFloatingStyle` + `uiMaterial.ImmersiveMaterial`（折射毛玻璃、边缘高光与悬浮投影），并在低版本系统（API 17–25）、关闭模糊或平板侧边栏时自动无损回退至传统 `FloatBar` 样式；同时将右下角代理启停按钮限定在主页（可选代理页），彻底避免遮挡配置页与更多页。
- 重构配置卡片与添加/编辑配置页面 UI：移除可选账号服务商（BitzNet / 萤火虫）登录及全部衍生轮询/凭据代码，移除配置卡片“尚未获取套餐额度”占位提示；优化配置卡片信息层级与选中态边框，修复添加配置页嵌套列表错位、双触发开关与顶部留白问题。
- 重构并修复「一键网络测速」多项实机 Bug：修复 `bandwidth_economy` 测速结果在 `nodeQualityBrief` 中被误判为“旧版测速结果，请重测”的问题；修复双列节点卡片协议文本把延迟数字挤出屏幕的排版缺陷；将测速中 50×50 溢出圆钮升级为自适应毛玻璃胶囊并支持点击随时停止；精简确认弹窗且保留取消入口；初筛自动跳过订阅信息占位节点并将单节点超时从 10s 收敛至 5.5s 内。
- 同步更新应用内用户协议、隐私声明（全 4 种语言）、关于/检查更新页及崩溃反馈页的维护者与仓库信息（`BaiLe (ykandbl)` / `https://github.com/ykandbl/ClashBox-Enhanced`）。
- 扩展配置加载瞬态故障恢复范围（覆盖核心冷启动未就绪与重载瞬态错误），减少首次导入误报“核心待重载”。
- 修复订阅下载请求未对 URL 去首尾空白导致的 404 问题、修复 C++ N-API 日志参数告警，并适配 DevEco Studio 26.0.1 及外置盘构建/测试脚本自动探测与 `.sign`/`.tools` 公开审计保护。

## 2.0.0 · 2026-09-24 · BaiLe 维护分支

从上游 1.7.4 基线和工作区已有的 1.8.0 开发状态开始，进入自维护大版本。

- 修复 VPN 启动、停止、快速重启、前后台恢复和蜂窝网络切换时的连接稳定性问题。
- 修复消息停在“正在发送”、核心待重载、冷启动加载失败、节点无法切换等问题。
- 修复旧订阅失败状态复活造成的后台重试风暴，减少 Telegram 等长连接反复重连。
- 优化订阅导入、格式兼容、校验失败保护、配置数据库并发写入和自动更新调度。
- 优化节点测速的进度保持、页面切换、结果稳定性和后台切回后的 UI 状态。
- 优化 TUN、DNS、IPv6、MTU、socket 保护、TCP 长连接和安卓兼容容器适配。
- 修复配置编辑页面底部内容被遮挡等界面问题。

## 1.7.4 · 上游基线

本地 Git 历史中可追溯的上游版本基线。包含核心升级、本地网卡注入、配置编辑与 YAML 解析优化、大配置下载、访问控制在线搜索及相关体验修复。

接手时本地工作区曾使用 `1.8.0` 作为开发版本号，未找到与之对应的上游正式版本记录；因此应用内历史以可追溯的 `1.7.4` 作为原作者版本和自维护版本的分界。

后续每次发布都需要同时更新：

1. `AppScope/app.json5` 中的 `versionName` 和 `versionCode`；
2. `entry/src/main/ets/components/Start/UpdateLog.ets` 顶部历史条目；
3. 本文件顶部的版本记录；
4. release HAP 构建产物和真机回归记录。
