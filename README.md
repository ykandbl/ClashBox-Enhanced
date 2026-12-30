<div align="center">

<img src="docs/assets/clashbox-enhanced-hero.png" alt="ClashBox Enhanced" width="100%">

[![Latest Release](https://img.shields.io/github/v/release/ykandbl/ClashBox-Enhanced?display_name=tag&style=flat-square&color=4f8cff)](https://github.com/ykandbl/ClashBox-Enhanced/releases/latest)
[![Platform](https://img.shields.io/badge/HarmonyOS-5.0.5%2B%20%2F%207.0-111827?style=flat-square)](https://www.harmonyos.com/)
[![Core](https://img.shields.io/badge/Mihomo-v1.19.36-20a4f3?style=flat-square)](proxy_core/src/flclash)

[中文](#中文) · [English](#english) · [Releases](https://github.com/ykandbl/ClashBox-Enhanced/releases) · [上游项目](https://github.com/xiaobaigroup/ClashBox)

</div>

## 中文

基于 [ClashBox](https://github.com/xiaobaigroup/ClashBox) 的 HarmonyOS 自维护分支，从上游 `1.7.4` 分叉继续维护，当前版本 `2.4.0`，支持 HarmonyOS 5.0.5 (API 17) 及以上系统（已适配 HarmonyOS 7 / API 26）。

> Release 里提供的是**未签名 HAP**，下载后需要用自己的 HarmonyOS 签名证书重新签名才能安装。

### 主要改动

- **内核与网络**：升级至 Mihomo `v1.19.36-ohos.r45` 及配套 gVisor，内置最新 MetaCubeX Geo 数据库。接入物理网卡 DNS 同步与防自环过滤、切网/切节点时的 DoH 与 DNS 连接池重置、TUN / Fake-IP 冲突自检、物理网卡识别修复，以及 `ProcessBridge` 的 UID 缓存优化，减少切网、休眠恢复及长连接应用（Telegram、ChatGPT、Gemini 等）的断流与反复重连。
- **UI 与系统适配**：适配 HarmonyOS 7 原生「沉浸光感」悬浮底栏，低版本系统（API 17–25）和平板侧栏自动回退到传统样式；代理页支持多关键词实时搜索节点；设置内「运行诊断」支持一键复制脱敏报告、查看物理网卡/DNS 自检与一键连通性体检；移除第三方机场账号登录和额度查询代码，整理了配置卡片和添加配置页的排版。
- **订阅与测速**：修复订阅拉取、URL 首尾空格 404、冷启动误报「核心待重载」等问题；重写一键网络测速，跳过占位信息节点，支持中途取消并缩短单节点超时。
- **应用内检查更新**：在「设置 → 关于 → 检查更新」可直接查看更新说明与全版本累计下载量，支持一键下载未签名安装包并分享去签名。
- **本地构建内核**：仓库包含 `libflclash` 的 Go / N-API 封装、Mihomo 与 gVisor 子模块、VPN Extension / TUN / IPC 适配层和构建脚本。预编译 `.so` 不放进 Git，运行构建脚本时会在本地自动编译。

完整更新记录见 [RELEASE_HISTORY.md](RELEASE_HISTORY.md)。

### 下载安装

前往 [Releases](https://github.com/ykandbl/ClashBox-Enhanced/releases/latest) 下载：

- `ClashBox-Enhanced-v2.4.0-unsigned.hap`：未签名安装包，下载后直接签名安装。
- `ClashBox-Enhanced-v2.4.0-unsigned.hap.gz`：同款包的 gzip 压缩版（体积更小），先 `gunzip` 解压再签名安装。

### 从源码构建

需要 DevEco Studio（含 ArkTS / C++ SDK）和 OHOS Go 工具链（仅首次编译内核时需要）。

```bash
git clone --recurse-submodules https://github.com/ykandbl/ClashBox-Enhanced.git
cd ClashBox-Enhanced
./scripts/build-public-unsigned.sh
```

脚本会安装各模块依赖；若本地没有 `proxy_core/libs/arm64-v8a/libflclash.so`，会自动编译内核，构建产物位于：

```text
entry/build/release/outputs/default/entry-default-unsigned.hap
```

本地调试签名请配置在未被 Git 跟踪的 `build-profile.json5` 中（仓库内的 `build-profile.public.json5` 不含签名信息）。

### 回归检查

```bash
node scripts/audit-public-snapshot.cjs
node scripts/test-p0-regression.cjs
node scripts/test-bitz-subscription.cjs
node scripts/verify-stability-invariants.cjs
node scripts/test-rpc-socket-lifecycle.cjs
node scripts/test-node-delay.cjs
node scripts/test-node-quality.cjs
node scripts/test-network-safeguards.cjs
```

## English

A self-maintained fork of [ClashBox](https://github.com/xiaobaigroup/ClashBox) for HarmonyOS, branched from upstream `1.7.4`. Current release is `2.4.0`, supporting HarmonyOS 5.0.5 (API 17) through HarmonyOS 7 (API 26).

> Releases ship **unsigned HAP** files. Sign them with your own HarmonyOS signing credentials before installing.

### What's in this fork

- **Core & Networking**: Ships Mihomo `v1.19.36-ohos.r45` with patched gVisor and updated MetaCubeX Geo databases. Syncs physical interface DNS with self-loop filtering, flushes DoH/DNS pools on network handovers and node switches, checks TUN / Fake-IP CIDR overlaps, skips `vpn-tun` during interface lookup, and caches UIDs in `ProcessBridge` to cut down disconnects and stuck long-lived connections (Telegram, ChatGPT, Gemini, etc.).
- **UI & System Integration**: Supports HarmonyOS 7 native immersive floating tab bar with automatic fallback on API 17–25 and tablet layouts; adds multi-keyword node search on the Proxy tab; upgrades Runtime Diagnostics with clipboard copy, live physical network/DNS health checks, and quick connectivity probes; removes optional provider logins and quota polling; tidies up configuration cards and the add-config sheet.
- **Subscriptions & Speedtest**: Fixes URL whitespace handling, cold-start reload races, and failed-update recovery; rewrites one-click speedtest with info-node filtering, mid-run cancellation, and shorter per-node timeouts.
- **In-App Updates**: View release notes and total downloads under `Settings → About → Check Updates`, download the unsigned HAP directly to Downloads, and share it for signing.
- **Source-built Core**: Includes the Go / N-API `libflclash` wrapper, pinned Mihomo and gVisor submodules, VPN Extension / TUN / IPC glue, and build scripts. Prebuilt `.so` binaries stay out of Git and are compiled locally on demand.

See [RELEASE_HISTORY.md](RELEASE_HISTORY.md) for the full changelog.

### Download

Grab the latest build from [GitHub Releases](https://github.com/ykandbl/ClashBox-Enhanced/releases/latest):

- `ClashBox-Enhanced-v2.4.0-unsigned.hap` — unsigned HAP, ready to sign and install.
- `ClashBox-Enhanced-v2.4.0-unsigned.hap.gz` — gzip-compressed copy of the same HAP (`gunzip` before signing).

### Build from source

Requires DevEco Studio and the OHOS Go toolchain (for compiling `libflclash.so` on first run).

```bash
git clone --recurse-submodules https://github.com/ykandbl/ClashBox-Enhanced.git
cd ClashBox-Enhanced
./scripts/build-public-unsigned.sh
```

The build writes to `entry/build/release/outputs/default/entry-default-unsigned.hap`. Keep personal signing configs in the untracked `build-profile.json5`.

### Credits

Built on [ClashBox](https://github.com/xiaobaigroup/ClashBox), [Mihomo](https://github.com/MetaCubeX/mihomo), [gVisor](https://github.com/google/gvisor), and [FlClash](https://github.com/chen08209/FlClash). Original authors and contributors remain credited in the app's About page and respective license files.
