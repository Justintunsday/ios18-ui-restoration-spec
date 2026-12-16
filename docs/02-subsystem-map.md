# 02 — 子系统架构与进程拓扑图（Subsystem Map）

本文档梳理 **Main Screen（SpringBoard）** 与 **PosterBoard** 在 iOS 系统中的进程边界、核心私有框架分工以及跨进程协作关系，作为后续版本差异分析的基准地图。

---

## 1. 宏观架构关系

```mermaid
flowchart TD
    subgraph UI_Shell["Main Screen (SpringBoard 进程)"]
        SB["SpringBoard.app / SpringBoard.framework"]
        SBH["SpringBoardHome.framework (主屏图标/Dock/文件夹/分页)"]
        CS["CoverSheet.framework (锁屏交互与通知层)"]
        SBUI["SpringBoardUI / SpringBoardFoundation"]
    end

    subgraph Poster_Subsystem["PosterBoard 子系统"]
        PB["PosterBoard.app (壁纸画廊/编辑器/管理宿主)"]
        PBS["PosterBoardServices (XPC 服务与数据模型)"]
        PK["PosterKit (Poster 渲染协议与视图组件)"]
        PBUI["PaperBoardUI (锁屏/主屏壁纸实时合成视图)"]
        PEXT["Poster Extensions (ExtensionKit 独立壁纸扩展进程)"]
    end

    subgraph System_Infra["底层支撑进程与框架"]
        FB["FrontBoard / BoardServices (Scene 生命周期管理)"]
        BB["backboardd (输入事件与合成管线)"]
        CHR["chronod / ChronoServices (小组件时间线与快照)"]
        CA["QuartzCore / CoreAnimation / UIKit / SwiftUI"]
    end

    SB --> SBH
    SB --> CS
    SB --> SBUI
    CS <-->|"壁纸视图托管 / 场景同步"| PBUI
    SBH <-->|"主屏背景与模糊联动"| PBUI
    PBUI <-->|"XPC 配置读取"| PBS
    PB --> PK
    PB --> PBS
    PB <-->|"ExtensionKit 托管"| PEXT
    SB <-->|"Scene / Workspace"| FB
    PB <-->|"Scene / Workspace"| FB
    SBH <-->|"小组件数据"| CHR
    CS <-->|"锁屏小组件"| CHR
    UI_Shell --> CA
    Poster_Subsystem --> CA
    FB --> BB
```

---

## 2. Main Screen（完整主屏幕）关键模块清单

| 模块 / 框架 | 职责概述 | 还原关注重点 |
| :--- | :--- | :--- |
| `SpringBoard` | 系统顶层 UI 宿主与全局状态协调 | 窗口层级、解锁入场动画、App 启动/返回转场、全局外观状态传递 |
| `SpringBoardHome` | 完整主屏幕核心实现（自由网格、大小图标与色调模式、Dock、Folder、Page Control、Edit Pages、App Library、Today View、Customize 面板、Widget Gallery） | **核心主战场**：全部主屏视图层级、几何布局度量、编辑态交互与图标/文件夹/资源库容器 |
| `SpotlightUI` / `SpotlightUIInternal` | 主屏下拉 Spotlight 搜索框、键盘联动模糊层与搜索结果视图 | 下拉手势过渡曲线、搜索框胶囊材质与结果卡片样式 |
| `CoverSheet` | 锁屏界面交互、时钟容器、通知列表与解锁手势 | 锁屏元素布局、与 PosterBoard 的图层叠加及解锁进主屏衔接 |
| `SpringBoardFoundation` | 共享基础工具、壁纸可读性（Legibility）适配辅助、材质与外观配置 | 材质（Material/Backdrop）预设值、壁纸调暗与文字对比度适配逻辑 |
| `CoreMaterial` / `MaterialKit` | 系统级毛玻璃、半透明材质与渲染配方（Recipe） | **高优先级**：iOS 18 传统毛玻璃材质与 iOS 26 新材质管线的核心差异源 |

---

## 3. PosterBoard 关键模块清单

| 模块 / 框架 | 职责概述 | 还原关注重点 |
| :--- | :--- | :--- |
| `PosterBoard.app` | 负责锁屏切换画廊（Gallery）与壁纸编辑器的独立系统应用 | 切换器卡片透视、编辑器工具栏与交互流程 |
| `PosterKit` | 定义 Poster 外观、时钟样式、配色、字体与编辑控件协议 | 锁屏时钟排版度量、颜色/材质控件配置项 |
| `PaperBoardUI` | 在 SpringBoard 中实际承接壁纸渲染、景深前景/背景分离与模糊切换的视图层 | 锁屏→主屏解锁动画、主屏壁纸模糊参数、景深层叠加 |
| `PosterBoardServices` | 提供跨进程 Poster 配置存储、激活切换与元数据同步 | 数据模型兼容性（决定为何不能直接混用不同版本数据存储） |
| `ChronoServices` | 管理主屏与锁屏小组件的渲染托管与样式环境 | 小组件背景材质、Tint 模式与圆角规格 |

---

## 4. 分析边界提示

- **渲染材质解耦原则**：很多视觉变化并非硬编码在 `SpringBoardHome` 或 `PosterBoard` 内部，而是由底层的 `CoreMaterial`、`UIKit` 视觉效果视图（`UIVisualEffectView` / Backdrop layer）及 SwiftUI 材质 API 统一驱动。
- **跨进程一致性**：锁屏壁纸由 `PosterBoard` 编辑保存、由 `ExtensionKit` 扩展进程渲染、再经由 `PaperBoardUI` 合成到 `SpringBoard` 的 `CoverSheet` 窗口中，因此任何理论还原方案都必须同时考虑 **编辑态（PosterBoard）** 与 **呈现态（PaperBoardUI / SpringBoard）** 的视觉对齐。
