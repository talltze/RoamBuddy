<p align="center">
  <img src="Resources/AppLogo.png" alt="漫游助手 RoamBuddy" width="112" height="112" style="border-radius: 26px;">
</p>

<h1 align="center">漫游助手 · RoamBuddy</h1>

<p align="center">
  <a href="https://github.com/talltze/RoamBuddy/releases/latest"><img src="https://img.shields.io/badge/version-1.0.0-0A84FF" alt="Version"></a>
  <a href="https://github.com/campsv/CarrierSwitch"><img src="https://img.shields.io/badge/based%20on-campsv%2FCarrierSwitch-blue?logo=github" alt="Upstream"></a>
  <a href="#兼容性"><img src="https://img.shields.io/badge/iOS-26.0%2B-black?logo=apple" alt="iOS 26.0+"></a>
  <a href="https://github.com/talltze/RoamBuddy"><img src="https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift" alt="SwiftUI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPLv3-blue" alt="GPL-3.0"></a>
</p>

> [!IMPORTANT]
> **开源重构与原作者声明**：**漫游助手（RoamBuddy）** 是基于 **[campsv/CarrierSwitch](https://github.com/campsv/CarrierSwitch)**（`v1.5.0`，原作者：**[campsv](https://github.com/campsv)**）的开源重构版本，严格遵循 **GNU GPL v3.0-or-later** 协议。底层双卡 Carrier Bundle 符号链接切换核心引擎（`CarrierEngine` / `CarrierTelephony`）、活跃数据卡槽识别、原子替换与失败自动回滚、`0555` 目录锁机制及主机测试体系均源自原作者 [campsv](https://github.com/campsv) 的出色工作。欢迎前往原项目点 Star 支持原作者！

## 主要功能

| 模块 | 说明 |
| --- | --- |
| 选择漫游提供商 | 首页直出双卡状态与对称提供商卡片：**C 系列基带首选**（**中国移动** `46000`、**中国联通** `46001`、**中国电信** `46003`、**中国广电** `46015`）置顶，下方对称排布 **高通基带首选**（**非公网络** `315010`）与 **自定义方案**（纯净手动输入目标代码或 `.bundle` 名称，内置 `3 HK` / `CSL` / `SmarTone` / `CMHK` / `CTM` / `CTMO` 原厂快捷填入），支持切换前自动备份与「切后防还原」自动锁定 |
| APN 描述文件生成 | 在锁定运营商后没有 5G SA 或者无网络时，通过首页快捷入口（`CMHK` / `CTM` / `更多 · 自定义`）纯本地生成标准 Apple `com.apple.cellular` 描述文件，内置本机 `127.0.0.1` 回环服务一键拉起 Safari 安装，支持导出文件、源码预览与双卡限制提醒 |
| 备份恢复与一键还原 | 独立「备份恢复」页提供双卡快照总览、统一历史备份库与「还原所有配置」应急重置：一键解锁并清空 `BundleLinks` / `Library/Preferences` / `Overlay` 三个目录内全部文件（保留目录本身），重启重建原厂配置 |
| 沙盒排查与自动更新 | 内置 `worse_query` / `hotd0g` 调度策略切换、`hotd0g` 中转文件夹设置、LiveContainer 访问缓存修复、诊断日志导出，以及设置页底部的 GitHub Releases 自动检查更新 |

## 下载与安装

前往 [Releases](https://github.com/talltze/RoamBuddy/releases/latest) 下载：

- **`RoamBuddy.ipa`**（推荐）：默认留空 Entitlements，直接适配 **LiveContainer**、SideStore / AltStore 与免费个人证书重签（支持 `hotd0g` 与 LiveContainer 继承的 `worse_query`）。
- **`RoamBuddy-AppGroup.ipa`**：附带 `group.com.talltze.roambuddy`，供独立安装且签名证书支持 App Group 授权的场景优先走 `worse_query`。

> 切换或恢复配置后，**重启 iPhone 生效**。建议保持「切后防还原」开启，防止重启后被系统覆盖回默认指向。

## 兼容性

- **系统要求**：**iOS 26.0 及以上**
- **访问通道**：内置 **WQAccess 0.9.75** 双通道沙盒访问层，支持 `worse_query`（iOS 26.0–27.3 beta 1）与 `hotd0g`（iOS 27+，需在「设置 → 设置 hotd0g 中转文件夹」中任选「我的 iPhone」下一个普通文件夹作为 FileProvider 中转标记）

## 构建与测试

需要 macOS 与 Xcode（支持 iOS 26 SDK）：

```bash
# 运行 macOS 主机引擎与 APN 描述文件单元测试
./scripts/test_host.sh

# 编译打包未签名 / ad-hoc IPA
./scripts/build.sh
```

## 开源致谢

- **[campsv — CarrierSwitch](https://github.com/campsv/CarrierSwitch)**（`v1.5.0`，GNU GPL v3.0）：本项目所基于的原版双卡运营商符号链接切换项目与核心引擎作者
- **[Christoph Kolbicz (kolbicz) — WQ Files / WQAccess 0.9.75](https://github.com/kolbicz/WQFiles)**（GNU GPL v3.0）：双通道沙盒访问层（`Sources/ObjC/Vendor/WQAccess/*`，未修改原样保留）
- **[Simon Münch (lostfnm) — hotd0g](https://github.com/lostfnm/hotd0g)**（GNU GPL v3.0）：基于 Siri VoiceShortcuts XPC 与 FileProvider 书签的免越狱沙盒访问底层方案
- **[Taj C (forcequitOS) — worse_query](https://github.com/forcequitOS/worse_query)**（GNU GPL v3.0）：基于 App Group Caches 符号链接交换的沙盒访问通道
- **[talltze — GlassKing](https://github.com/talltze/GlassKing)** & **[Mikasa-san — Samae](https://github.com/Mikasa-san/Samae)**（GNU GPL v3.0）：界面架构与构建脚本参考

## Contributors

- **[talltze](https://github.com/talltze)** — 项目维护与需求设计
- **[Gemini](https://github.com/apps/gemini-code-assist)**（`gemini-code-assist[bot]`）— AI 协同开发与测试

## 免责声明

SA 漫游测速与个人技术研究专项，风险自负。核心切卡与 APN 生成纯本地离线运行，仅在检查更新时请求 GitHub Releases，不收集隐私、不做遥测。Apple、iPhone、iOS、中国移动、中国联通、CMHK、CTM 等商标归各自权利人所有，本项目与其均无关联。

## 许可证

本项目严格遵循上游原项目 **[GNU GPL v3.0 or later](LICENSE)** 许可证开源，完整开源声明见 [`Resources/OpenSourceNotice.txt`](Resources/OpenSourceNotice.txt)。

Original Copyright © 2026 campsv · Modifications © 2026 talltze & contributors.
