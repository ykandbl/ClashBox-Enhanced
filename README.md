<div align="center">

<img src="docs/assets/clashbox-enhanced-hero.png" alt="ClashBox Enhanced" width="100%">

[![Latest Release](https://img.shields.io/github/v/release/ykandbl/ClashBox-Enhanced?display_name=tag&style=flat-square&color=4f8cff)](https://github.com/ykandbl/ClashBox-Enhanced/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/ykandbl/ClashBox-Enhanced/total?style=flat-square&color=10b981)](https://github.com/ykandbl/ClashBox-Enhanced/releases)
[![Platform](https://img.shields.io/badge/HarmonyOS-5.0.5%2B%20%2F%207.0-111827?style=flat-square)](https://www.harmonyos.com/)
[![Core](https://img.shields.io/badge/Mihomo-v1.19.36-20a4f3?style=flat-square)](proxy_core/src/flclash)
[![License](https://img.shields.io/badge/License-GPL--3.0-6366f1?style=flat-square)](LICENSE)

[中文](#中文) · [English](#english) · [Releases](https://github.com/ykandbl/ClashBox-Enhanced/releases) · [上游项目](https://github.com/xiaobaigroup/ClashBox)

</div>

## 中文

基于 [ClashBox](https://github.com/xiaobaigroup/ClashBox) 维护的 HarmonyOS 客户端分支，当前版本 `2.5.1`，兼容 HarmonyOS 5.0.5 至 HarmonyOS 7.0。

> Release 仅提供**未签名 HAP** 安装包，下载后需使用个人 HarmonyOS 签名证书重新签名后安装。

### 功能概览

- **连接与后台稳定性**：内置 Mihomo `v1.19.36` 内核与 Geo 数据库，针对 HarmonyOS 网络切换、后台驻留与内存回收进行了持续优化，支持断线自动恢复与 2in1 设备原生后台保活，并完整兼容 HarmonyOS 5 / 6 / 7。
- **网络工具与诊断**：提供流媒体与 AI 服务解锁检测、规则匹配测试、今日 / 7 天 / 30 天流量统计、JS 覆写脚本、节点批量延迟测速以及一键快捷分流规则。
- **多端适配与系统集成**：支持 HarmonyOS 7 原生沉浸光感悬浮底栏（低版本自动回退），适配折叠屏、平板自由多窗与电脑端窗口布局，提供桌面服务卡片、信任 Wi-Fi 自动暂停与节点异常通知。
- **配置管理与数据备份**：支持链接、剪贴板、相机扫码、相册识码与本地文件导入配置；支持本地 ZIP 完整备份恢复，以及应用内版本更新检查与下载。
- **问题反馈**：在「设置 → 运行与诊断」与「设置 → 关于」提供免 GitHub 账号的一键反馈入口，可自动生成脱敏的设备与运行诊断报告，也可直接在本仓库提交 Issue。

完整更新记录见 [RELEASE_HISTORY.md](RELEASE_HISTORY.md)。

### 下载安装

前往 [Releases](https://github.com/ykandbl/ClashBox-Enhanced/releases/latest) 下载：

- `ClashBox-Enhanced-v2.5.1-unsigned.hap`：未签名安装包，下载后直接签名安装。
- `ClashBox-Enhanced-v2.5.1-unsigned.hap.gz`：同款包的 gzip 压缩版（体积更小），先 `gunzip` 解压再签名安装。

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
./scripts/run-all-checks.sh
```

## English

A HarmonyOS fork of [ClashBox](https://github.com/xiaobaigroup/ClashBox). Current version is `2.5.1`, supporting HarmonyOS 5.0.5 through HarmonyOS 7.0.

> Releases distribute **unsigned HAP** packages. Sign them with your own HarmonyOS signing credentials before installation.

### Highlights

- **Connection & Background Stability**: Powered by Mihomo `v1.19.36` with updated Geo databases. Includes network handover recovery, background retention and memory management improvements, automatic reconnect, native 2in1 keep-alive, and compatibility across HarmonyOS 5, 6, and 7.
- **Networking & Diagnostic Tools**: Built-in AI and streaming unlock checks, rule match testing, daily / 7-day / 30-day traffic statistics, JS override scripts, batch node latency tests, and quick routing rules.
- **Multi-Device & System Integration**: Adapts to HarmonyOS 7 native immersive floating navigation with automatic fallback on earlier versions; supports foldables, tablet freeform windows, desktop layouts, home-screen widgets, trusted Wi-Fi auto-pause, and node anomaly alerts.
- **Profiles, Backup & Updates**: Import profiles via URL, clipboard, camera QR, album QR, or local YAML; full local ZIP backup and restore; in-app release update checks and unsigned HAP downloads.
- **Issue Reporting**: Built-in one-tap feedback in `Settings → Runtime Diagnostics` and `Settings → About` (no GitHub account required) with redacted device and runtime diagnostics, alongside GitHub Issues.

See [RELEASE_HISTORY.md](RELEASE_HISTORY.md) for the full changelog.

### Download

Grab the latest build from [GitHub Releases](https://github.com/ykandbl/ClashBox-Enhanced/releases/latest):

- `ClashBox-Enhanced-v2.5.1-unsigned.hap` — unsigned HAP, ready to sign and install.
- `ClashBox-Enhanced-v2.5.1-unsigned.hap.gz` — gzip-compressed copy of the same HAP (`gunzip` before signing).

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
