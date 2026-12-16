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
| [06-code-level-targets.md](docs/06-code-level-targets.md) | 代码级逆向靶点与 Windows 静态分析工作流手册（`MS-01`–`MS-12` / `PB-01`–`PB-06` 类族映射） |
| [tools/objc_header_diff.py](tools/objc_header_diff.py) | Windows 原生 Python Clean-Room ObjC 头文件/符号 Diff 工具（零第三方依赖） |
| [spec-code/README.md](spec-code/README.md) | Clean-Room 理论覆写代码蓝图（材质、布局、扩展回退与 PosterBoard 契约） |
| [tweak/README.md](tweak/README.md) | Clean-Room ElleKit / Theos 插件 MVP（v0.1.0 L1 `UIGlassEffect` 回退 + 运行时符号探针，支持 GitHub Actions 自动编译 `.deb`） |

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
│   ├── 05-legal-and-compliance.md
│   └── 06-code-level-targets.md
├── tools/
│   ├── README.md
│   ├── objc_header_diff.py        # Windows 原生 ObjC 头文件/符号结构 Diff 工具
│   └── test_objc_header_diff.py   # 合成样例单元测试
├── spec-code/
│   ├── README.md
│   ├── include/RestorationConfig.h
│   └── modules/                   # Clean-Room 理论覆写代码蓝图（非可执行注入代码）
└── prototype/                     # Phase 4 Clean-Room 视觉与交互对比原型（SwiftUI / UIKit）
```

## 当前项目状态

- **阶段**：Phase 3 已完成规范定稿与代码级工具链/蓝图搭建；随时可导入本地合法符号执行全量 Diff，或进入 Phase 4 Clean-Room 原型验证。
- **目标设备**：iPhone 16（`iPhone17,3`，A18 / `arm64e`）
- **目标系统**：iOS 26.6.2
- **参照基线**：iOS 18.5（完整主屏幕 + PosterBoard）
