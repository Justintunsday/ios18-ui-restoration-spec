# 01 — 项目立项书与范围边界（Project Charter & Scope）

## 1. 基本信息

| 项目字段 | 内容 |
| :--- | :--- |
| **项目名称** | iOS 18 Main Screen & PosterBoard Restoration Spec |
| **立项日期** | 2026-12-16 |
| **项目性质** | 理论架构研究 / UI 行为还原规范（非越狱环境，不做实机部署） |
| **目标硬件** | iPhone 16（A18 SoC，`arm64e`） |
| **目标系统** | iOS 26.6.2 |
| **参照基线** | iOS 18.5（完整主屏幕与 PosterBoard） |
| **托管方式** | GitHub（仅托管文档、分析记录、自研脚本与 Clean-Room 原型） |

---

## 2. 立项背景与核心问题

iOS 26 系列在主屏幕（Main Screen / SpringBoardHome）、锁屏（CoverSheet）及壁纸/海报表层（PosterBoard）上引入了显著的视觉风格、材质管线与交互重构。本项目的核心研究问题为：

> 在不破坏 iOS 26.6.2 核心系统稳定性的前提下，从架构与 UI 渲染层面，究竟需要改变哪些模块、视图层级、材质参数与交互状态，才能将 **Main Screen** 与 **PosterBoard** 的外观及核心体验还原至 **iOS 18** 风格？

---

## 3. 技术可行性与现实约束

### 3.1 硬件与系统完整性边界（未越狱前提）

iPhone 16 运行的 iOS 26.6.2 具备以下系统级保护机制：

- **SSV（Signed System Volume）**：系统卷为加密封印快照，无法直接持久化替换系统文件。
- **AMFI / TXM（Trusted Execution Monitor）与私有 Entitlements**：`SpringBoard`、`PosterBoard` 等系统进程依赖 Apple 平台签名及大量受限私有权限（如 `com.apple.springboard.*`、`com.apple.posterboard.*`、`com.apple.frontboard.*`）。
- **PAC（Pointer Authentication）与 SPTM**：A18 硬件强校验指针签名与内存页权限。

因此，本项目**明确不涉及**任何实机绕过、漏洞挖掘或越狱实现，所有结论均以**理论设计规范与独立原型**形式沉淀。

### 3.2 为什么放弃“旧二进制直接移植”路线

即使假设存在可注入/可修改环境，将 iOS 18 的 `SpringBoard.app` 或 `PosterBoard.app` 直接移植至 iOS 26.6.2 仍存在不可逾越的耦合障碍：

1. **`dyld_shared_cache`（DSC）私有框架断层**：两个核心进程强依赖上百个私有框架的内部符号、ivar 布局与 Swift 元数据。
2. **XPC 与 BoardServices 协议演进**：与 `backboardd`、`runningboardd`、`chronod`、`FrontBoard` 的跨进程消息结构在跨大版本间存在不兼容变更。
3. **ExtensionKit 与第三方小组件/壁纸扩展兼容**：旧版 `PosterBoard` 无法正确托管遵循 iOS 26 SDK 协议的系统及第三方 Poster 扩展。

**结论**：本项目确立的技术路线为 **“基于 iOS 26.6.2 原生运行时骨架的视觉与行为层覆写设计（Runtime Override Spec）”**，而非旧版二进制搬运。

---

## 4. 范围定义（In-Scope / Out-of-Scope）

### In-Scope（本项目覆盖）

- **Main Screen（完整 iOS 18 主屏幕体系）**
  - **主屏页面与自由网格**：iOS 18 完整图标自由摆放网格、大/小图标切换（Large / Small，含隐藏标签态）、浅色/深色/自动/色调（Tinted）四种外观模式、角标（Badge）与长按快捷菜单（Haptic Touch Context Menu）
  - **Dock 栏**：经典几何尺寸、毛玻璃材质（`CoreMaterial` 配方）、图标间距与浅/深色自适应
  - **文件夹（Folders）**：桌面 3×3 缩略图标容器、展开/收起缩放过渡、内部背景模糊与标题编辑样式
  - **主屏小组件与叠放（Widgets & Stacks）**：各尺寸容器、iOS 18 拖拽角标缩放交互、智能叠放指示器、小组件库（Widget Gallery）添加面板
  - **自定义与编辑体系（Jiggle Mode & Customization）**：长按抖动编辑态、iOS 18 底部「自定义（Customize）」面板（图标大小/色调滑块/壁纸调暗）、页面管理概览（Edit Pages 隐藏与重排页面）、多图标拖拽与跨页搬运
  - **分页导航与全局入口**：底部「搜索」胶囊与分页圆点切换/滑动定位、主屏下拉 **Spotlight 搜索** 界面与背景模糊
  - **负一屏与最右页**：最左侧 **今日视图（Today View）** 布局与编辑流、最右侧 **App 资源库（App Library）** 分类卡片网格与字母索引列表
  - **核心转场动效**：主屏 ↔ App 启动/返回缩放归位动画、锁屏（CoverSheet）→ 主屏解锁入场动画
- **PosterBoard（壁纸与锁屏配置层）**
  - 锁屏时钟排版、字体度量、景深遮罩（Depth Effect）层级逻辑
  - Poster 切换画廊（Gallery）的卡片布局与缩放动效
  - Poster 编辑器（Editor）的控件结构与样式配置流
  - 锁屏与主屏壁纸配对联动（主屏模糊、纯色/渐变/照片配色、壁纸调暗与前景可读性 legibility）

### Out-of-Scope（明确排除）

- 任何越狱工具、内核漏洞研究、代码签名绕过或系统分区修改教程
- 在 GitHub 上存储或分发 Apple IPSW、解密固件、系统二进制或受版权保护的 UI 资产
- 控制中心（Control Center）、设置应用（Settings）或第三方 App 内部控件的全局主题化（后续如有需要另行开子项目）

---

## 5. 分阶段路线图（Roadmap）

| 阶段 | 名称 | 核心任务 | 交付标志 |
| :--- | :--- | :--- | :--- |
| **Phase 1** | **立项与基线锁定** | 锁定参照基线为 iOS 18.5；明确完整 Main Screen 与 PosterBoard 的 P0/P1 还原特性清单 | 已锁定基线 iOS 18.5 与完整主屏幕范围 |
| **Phase 2** | **子系统与结构差异测绘** | 梳理 SpringBoard 与 PosterBoard 的框架拓扑；在本地对比 iOS 18.5 与 iOS 26.6.2 的框架结构、类层级与扩展点变化 | 填完 `02-subsystem-map.md` 与 `03-version-delta.md` |
| **Phase 3** | **还原规范设计** | 针对核心视觉与交互差异，撰写模块级理论覆写方案（View 层级、Material/Backdrop 参数、Layout 度量、状态回调） | 完成 `04-restoration-spec.md` |
| **Phase 4** | **Clean-Room 原型验证** | 使用纯自研 SwiftUI/UIKit 代码复刻关键视觉界面与动效参数，进行 A/B 视觉比对 | `prototype/` 可编译运行并通过视觉对比检查 |
