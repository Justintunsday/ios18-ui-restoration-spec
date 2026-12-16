# iOS 18 Main Screen & PosterBoard Restoration Spec (Target: iOS 26.6.2 / iPhone 16)

> **项目性质声明**：本项目为一个**纯理论架构研究与 UI 还原规范项目**。目标设备为 **iPhone 16（A18 / `arm64e`）**，目标系统为 **iOS 26.6.2（当前未越狱）**。本项目不包含、也不研究任何越狱漏洞、系统签名绕过或安全机制破解方案。

## 项目背景与目标

本项目旨在系统性地研究 **iOS 18.5** 与 **iOS 26.6.2** 在 **完整 Main Screen（SpringBoard / SpringBoardHome / Today View / App Library / Spotlight / CoverSheet）** 与 **PosterBoard（锁屏/主屏壁纸与 Poster 渲染管理体系）** 上的架构、视图层级、材质渲染及交互差异，并输出一套面向未来理论适配环境的**非侵入式行为与视觉还原规范（Specification）**，辅以可独立运行的 Clean-Room 原型验证。

### 核心技术共识

1. **不做旧二进制直接移植**：跨大版本直接替换 `SpringBoard.app` / `PosterBoard.app` 在私有框架 ABI、`dyld_shared_cache` 符号、XPC 协议及系统权限校验上均不可行。
2. **聚焦行为与视觉层还原**：以视图层级差异、CoreAnimation 材质/滤镜参数、布局度量与状态机对齐为核心产出。
3. **严格遵守开源合规红线**：本仓库**严禁**提交任何 IPSW 固件包、系统二进制、私有框架提取物或受版权保护的系统视觉资源（详见 [05-legal-and-compliance.md](docs/05-legal-and-compliance.md)）。

## 文档导航

| 文档 | 说明 |
| :--- | :--- |
| [01-charter-and-scope.md](docs/01-charter-and-scope.md) | 项目立项书：目标定义、约束边界、可行性结论与分阶段路线图 |
| [02-subsystem-map.md](docs/02-subsystem-map.md) | 子系统拓扑图：SpringBoard 与 PosterBoard 涉及的核心进程与框架关系 |
| [03-version-delta.md](docs/03-version-delta.md) | 版本差异追踪表：iOS 18.5 与 iOS 26.6.2 的结构与界面变更记录 |
| [04-restoration-spec.md](docs/04-restoration-spec.md) | 理论还原设计规范：主屏、锁屏与 PosterBoard 的视觉/交互覆写方案 |
| [05-legal-and-compliance.md](docs/05-legal-and-compliance.md) | GitHub 合规与 Clean-Room 规范清单 |

## 目录结构

```text
ios18-ui-restoration-spec/
├── README.md
├── .gitignore
├── docs/
│   ├── 01-charter-and-scope.md
│   ├── 02-subsystem-map.md
│   ├── 03-version-delta.md
│   ├── 04-restoration-spec.md
│   └── 05-legal-and-compliance.md
├── tools/        # 本地自研分析/文档辅助脚本（不附带任何固件数据）
└── prototype/    # Clean-Room 视觉与交互对比原型（SwiftUI / UIKit）
```

## 当前项目状态

- **阶段**：Phase 1 — 立项完成，基线已锁定为 iOS 18.5，进入子系统结构差异测绘阶段。
- **目标设备**：iPhone 16（`iPhone17,3`，A18 / `arm64e`）
- **目标系统**：iOS 26.6.2
- **参照基线**：iOS 18.5（完整主屏幕 + PosterBoard）
