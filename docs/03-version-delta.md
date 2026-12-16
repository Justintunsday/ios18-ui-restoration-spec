# 03 — 版本差异追踪矩阵（iOS 18.5 vs iOS 26.6.2）

> 本文档仅记录**架构级与 UI 规范级的差异结论**（模块变化、视图层级演变、视觉参数与交互差异），不存放任何从 Apple 固件提取的原始二进制、完整符号表转储或专有资源文件。
>
> **研究方法与可信边界说明**：依据合规约定，本文档全部结论基于公开技术资料（WWDC25 官方视频与文档、Apple Developer Documentation、Apple 官方版本发布说明及可复现的公开界面行为观察）与架构推演完成，**未进行本地 IPSW 下载、固件解包或私有符号转储**。任何无法通过公开渠道直接核验的私有类名、ivar 偏移、内部 `.materialrecipe` 标识或私有浮点阈值均明确标示为“超出公开测绘边界 / 待 Phase 4 洁净室原型校准”，不作私有内部符号臆测。

---

## 1. 对比基线元数据

| 字段 | 参照基线（Source） | 目标系统（Target） |
| :--- | :--- | :--- |
| **系统版本** | iOS 18.5（已锁定） | iOS 26.6.2（继承 iOS 26.0–26.6.x Liquid Glass 架构基线） |
| **目标机型** | iPhone 16（`iPhone17,3`） | iPhone 16（`iPhone17,3`；`393 × 852 pt` `@3x`，顶部安全区 `59 pt` / 底部 `34 pt`，可用高度 `759 pt`） |
| **架构** | `arm64e` | `arm64e` |
| **Build 号** | `22F76`（已依据公开版本记录核验，2025-05-12 发布） | `23G90`（已依据公开版本记录核验，2026-09-08 发布；含蜂窝网络软件更新修复并延续 iOS 26.1/26.2 等桌面与锁屏定制演进） |

---

## 2. Main Screen（完整主屏幕）差异追踪表

| 编号 | 子区域 | iOS 18 特征基线 | iOS 26.6.2 现状观察 | 差异类型 | 理论还原优先级 | 状态 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `MS-01` | 应用图标、自由网格与角标 | 自由摆放网格、大/小图标（注：Large 隐藏标签尺寸已在 iOS 18 引入）、浅/深/自动/色调（Tinted）模式、传统角标与投影 | 引入基于 Icon Composer（`.icon` 多图层格式）的分层渲染管线、高光与边缘折射效果；新增 **Clear（透明玻璃）** 外观模式（与浅色/深色/色调并列）；图标与外层容器间采用同心圆角几何对齐（`ConcentricRectangle` 理念），角标与阴影融入玻璃层质感（Large 无标签模式在 iOS 26 下改为配合 Liquid Glass 质感与同心圆角重绘） | 材质 / 视图层 / 渲染管线 | P0 | 已完成公开信息测绘 |
| `MS-02` | Dock 栏 | 经典扁平毛玻璃胶囊背景（`CoreMaterial` 固定高斯模糊与饱和度配方）与固定间距 | 升级为 Liquid Glass 折射胶囊，随壁纸明暗与滚动内容动态产生镜面高光与边缘光影变化；内边距遵循图标到胶囊外框的同心圆角嵌套（concentric padding）；在 iOS 26.1+ 下同步响应系统 `Clear` / `Tinted` 玻璃显示切换 | 材质 / 几何 | P0 | 已完成公开信息测绘 |
| `MS-03` | 文件夹（Folder） | 经典半透明 3×3 缩略框与全屏居中高斯模糊展开框 | 桌面 3×3 缩略容器与展开后文件夹采用多深度分层折射玻璃容器（Liquid Glass），展开/收起由传统缩放+全屏强模糊转为流体形变（fluid morphing）与光学透镜边缘过渡 | 材质 / 动效 / 容器 | P0 | 已完成公开信息测绘 |
| `MS-04` | 主屏小组件与叠放 | 经典圆角不透明/高斯模糊材质、Smart Stack 指示器与交互式小组件；注：长按图标快捷转换为小组件及角标拖拽缩放均已在 iOS 18 引入并属 18.5 基线 | 新增面向 Clear/Tinted 主屏的 `WidgetRenderingMode.accented` 渲染管线（`widgetAccentable(_:)` / `widgetAccentedRenderingMode(_:)`），卡片底板替换为去饱和半透明折射玻璃；角标缩放与图标-小组件转换交互予以保留，但容器边缘高光与同心圆角随 Liquid Glass 重构 | 材质 / 渲染模式 / 交互 | P0 | 已完成公开信息测绘 |
| `MS-05` | 搜索胶囊与分页指示器 | 底部毛玻璃「搜索」胶囊、圆点滑动切换与隐藏页概览 | 搜索胶囊与分页指示器整体迁移为悬浮 Liquid Glass 胶囊与形变指示器，背景采样随壁纸实时自适应反差与折射亮边 | 视图 / 材质 | P1 | 已完成公开信息测绘 |
| `MS-06` | 编辑抖动与自定义面板 | Jiggle Mode、左上角 `Edit` 菜单（已包含 `Add Widget`、`Customize`、`Edit Pages`）、底部「自定义」面板（大小/浅深自动色调/壁纸调暗） | **保留上述三项 iOS 18 既有入口**，iOS 26 增量变化为：`Edit` 菜单新增 **`Edit Wallpaper`** 快捷入口（直连 PosterBoard 壁纸编辑）；底部「自定义」面板新增 **`Clear`** 外观选项，并与 iOS 26.1 `Clear`/`Tinted` 全局玻璃显示偏好联动，菜单与面板容器全面采用 Liquid Glass 浮层样式 | 交互 / 控件 / 菜单结构 | P1 | 已完成公开信息测绘 |
| `MS-07` | 长按快捷菜单（Context Menu） | 图标/小组件 Haptic Touch 弹出菜单、全屏高斯背景模糊与阴影（含 iOS 18 已有的图标-小组件尺寸快速切换行） | 菜单结构重构：削弱或移除全屏强背景模糊压暗，改为紧凑的 Liquid Glass 垂直形变展开面板；图标/动作列表切换为前置（leading-edge）字形排列，保留 iOS 18 的快速小组件尺寸切换行但以新玻璃分段控件呈现 | 材质 / 控件 / 布局 | P1 | 已完成公开信息测绘 |
| `MS-08` | App 资源库（App Library） | 最右页分类大文件夹（`3+4` 混合缩略格）、顶部固定搜索框与 A–Z 字母列表视图 | 分类容器替换为半透明磨砂/折射玻璃大卡片，色调随壁纸与系统 `Clear`/`Tinted` 模式动态偏移；分类展开至子网格及搜索列表切换采用流体玻璃容器过渡，取代 iOS 18 固定灰度/模糊盒子 | 布局 / 材质 / 动效 | P1 | 已完成公开信息测绘 |
| `MS-09` | 今日视图（Today View） | 最左负一屏垂直小组件流、经典高斯模糊卡片底板与底部「编辑」按钮 | 负一屏小组件卡片全面切换为 Liquid Glass 半透明折射面板并响应 `WidgetRenderingMode.accented` / 动态高光，顶部状态栏交界与底部编辑按钮同步采用悬浮玻璃胶囊形态 | 布局 / 材质 | P2 | 已完成公开信息测绘 |
| `MS-10` | 主屏下拉 Spotlight 搜索 | 顶部搜索栏、Siri 建议、结果卡片与下拉全屏高斯模糊渐变动效 | （仅限 iOS 26 主屏 Spotlight，不混同 macOS）：下拉唤起悬浮式 Liquid Glass 搜索胶囊与玻璃化建议/结果卡片，扩展结合 Apple Intelligence 的上下文建议流，背景过渡由全屏重度渐变模糊改为轻量级景深/形变过渡 | 交互 / 材质 / 动效 | P1 | 已完成公开信息测绘 |
| `MS-11` | 小组件库（Widget Gallery） | 添加小组件半屏弹窗、搜索栏与经典实体/模糊预览卡片 | 以 Liquid Glass 半屏表单（Sheet）呈现，预览卡片实时映射当前主屏的 `Full Color` / `Clear` / `Tinted`（`.accented`）玻璃渲染状态，尺寸切换与添加控件遵循新设计语言规范 | 布局 / 控件 / 预览渲染 | P2 | 已完成公开信息测绘 |
| `MS-12` | 主屏转场动效 | 解锁进主屏飞入、App 启动/返回图标弹性缩放与背景高斯模糊淡入淡出曲线 | 转向基于 `GlassEffectContainer` 理念的形变（morphing）与多深度层次过渡曲线：图标/文件夹展开与解锁入场减少传统高半径全屏模糊淡变，强化几何连续性与玻璃光泽过渡 | 动效 / 合成 | P1 | 已完成公开信息测绘 |

---

## 3. PosterBoard 与 CoverSheet 差异追踪表

| 编号 | 子区域 | iOS 18 特征基线 | iOS 26.6.2 现状观察 | 差异类型 | 理论还原优先级 | 状态 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `PB-01` | 锁屏时钟排版 | 固定顶部高度区域、固定字重与传统半透明/纯色字体样式 | 支持**自适应可拉伸时钟（Adaptive Time）**：用户可通过右下角拖拽手柄纵向拉伸时钟，系统亦可根据壁纸主体与通知堆叠动态调整时钟高度；新增专属 **Glass（玻璃）** 时钟样式并支持动态折射质感，且 **iOS 26.2** 新增独立的玻璃透明度/磨砂滑块以平衡可读性 | 布局 / 渲染 / 交互 | P0 | 已完成公开信息测绘 |
| `PB-02` | 景深效果（Depth Effect） | 静态前景人物/主体遮罩与固定高度时钟图层的二元叠加规则 | 在传统景深遮罩基础上引入 **Spatial Scenes（空间场景）**：基于端侧神经网络从普通 2D 照片合成深度图，并由陀螺仪与加速度计驱动倾斜视差（tilt parallax，非 6-DoF 空间位置追踪）；自适应时钟的拉伸区域、前景遮罩与玻璃通知卡片实时与该深度层次交互 | 图层合成 / 传感器视差 | P1 | 已完成公开信息测绘 |
| `PB-03` | 锁屏小组件、快捷按钮与通知 | 顶部日期行 + 时钟正下方固定位置小组件条 + 底部手电筒/相机等可自定义快捷圆钮（注：底部快捷按钮可替换已在 iOS 18 引入）+ 经典磨砂通知堆叠与左滑开相机 | **保留 iOS 18 快捷按钮可替换能力**，iOS 26 增量变化包括：（1）时钟拉伸或用户调整时，**锁屏小组件动态下推至底部快捷按钮上方停靠（bottom-docked）**；（2）快捷按钮与通知堆叠全面采用 Liquid Glass 折射与磨砂玻璃卡片；（3）**iOS 26.1** 在「设置 > 相机」新增 **`Lock Screen Swipe to Open Camera`** 开关控制锁屏左滑启动相机手势 | 布局 / 材质 / 手势配置 | P0 | 已完成公开信息测绘 |
| `PB-04` | Poster 切换画廊（Gallery） | 横向卡片轮播、底部自定义/焦点模式绑定条 | 与主屏 `Edit` 菜单新增的 **`Edit Wallpaper`** 入口直连，支持从主屏快速唤起壁纸切换流；画廊预览卡片集成 Spatial Scenes 视差预览与 Liquid Glass 底部操作栏，同时延续与焦点模式及主屏配对的绑定结构 | 交互 / 动效 / 入口流 | P1 | 已完成公开信息测绘 |
| `PB-05` | Poster 编辑器（Editor） | 字体/颜色半屏面板与传统景深/滤镜切换控件 | 编辑器新增时钟拉伸边框与右下角拖拽手柄、`Solid` / `Glass` 切换及 **iOS 26.2** 时钟玻璃透明度滑块、与系统 `Clear`/`Tinted` 玻璃模式联动的配色控制，以及 **Spatial Scene** 空间场景独立开关 | 交互 / UI 控件 | P2 | 已完成公开信息测绘 |
| `PB-06` | 锁屏→主屏解锁过渡 | 壁纸按固定曲线缩放并渐入主屏高斯模糊 | 解锁插值动画需同步协调 **Spatial Scenes** 视差归位（parallax settle）、**Glass** 自适应时钟淡出，以及壁纸从锁屏透亮质感向主屏模糊/调暗/玻璃折射层平滑过渡 | 动效 / 合成 | P1 | 已完成公开信息测绘 |

---

## 4. 框架与接口演进记录（基于公开资料与架构推演）

*注：本节依据 WWDC25 公开技术议题（Sessions 219、284、323、356）、Apple Developer Documentation 公开 API 及 `docs/02-subsystem-map.md` 的系统分层，对各核心框架的职责演进进行理论归纳；私有符号表、内部类继承树及未公开的 `.materialrecipe` 细节不在本研究本地核验范围内。*

- **SpringBoardHome 变更摘要**：在保持自由网格、Jiggle Mode、`Edit Pages`、App Library `3+4` 结构及 iOS 18 既有的「大/小图标」「长按图标转小组件」能力基础上，将主屏视觉层接入 Liquid Glass 渲染模型（支持 `Clear` 模式、Icon Composer 多层 `.icon` 资源解析与同心圆角几何嵌套）；`Edit` 菜单增量扩展了 `Edit Wallpaper` 跨子系统跳转入口，且 Haptic Touch 上下文菜单与文件夹/Spotlight 过渡弱化了全屏重度高斯背景模糊，转向紧凑型玻璃形变容器（类比公开 `GlassEffectContainer` 设计范式）。
- **CoverSheet 变更摘要**：负责在锁屏呈现端协调 `Adaptive Time` 可变高度时钟容器与底部通知/小组件区域的动态避让布局（包括时钟放大时将小组件下推至底部 Docked 区域）；通知堆栈与底部快捷控制按钮迁移至 `UIGlassEffect` 对应的系统级折射玻璃材质，并在交互响应层接入 iOS 26.1 引入的 `Lock Screen Swipe to Open Camera` 策略开关判断。
- **PosterBoard / PosterKit / PaperBoardUI 变更摘要**：`PosterBoard` 与 `PosterKit` 在编辑态扩展了时钟缩放边界框控制、Glass 风格与透明度滑块（iOS 26.2）以及基于端侧深度估计的 **Spatial Scenes** 开关与元数据配置；`PaperBoardUI` 在呈现态负责将扩展渲染内容、陀螺仪/加速度计驱动的 2D-to-Depth 倾斜视差、前景遮罩与自适应时钟层合成至 `CoverSheet`，并在解锁时与 `SpringBoardHome` 协同完成壁纸视差收敛与主屏可读性（legibility）过渡。
- **CoreMaterial / 视觉特效管线变更摘要**：由 iOS 18 以“固定高斯模糊半径 + 饱和度增益 + 半透明纯色叠加”为核心的静态/分段配方体系，演进为以 **Liquid Glass** 为主导的光学合成管线（公开层对应 UIKit `UIGlassEffect` / `UIVisualEffectView` 与 SwiftUI `.glassEffect(_:in:)` / `GlassEffectContainer`），具备实时背景光线折射、镜面高光（specular highlights）、滚动与壁纸感知的动态反差适配（含 iOS 26.1 `Clear`/`Tinted` 全局切换），同时 Apple 为第三方应用保留了 `UIDesignRequiresCompatibility`（`Info.plist` 临时过渡键）作为架构级降级先例，证明视觉管线解耦可在保留宿主骨架的前提下实现材质回退。

---

## 5. 公开参考来源与可追溯清单

| 编号 | 来源类别 | 文档 / 议题 / 版本标识 | 核心核验内容 |
| :--- | :--- | :--- | :--- |
| `REF-01` | Apple 版本发布记录 | **iOS 18.5（Build `22F76`）** — 2025-05-12 发布（Apple Security & Release Notes / 公开 Build 索引） | 锁定对照基线版本号、Build 号与发布日期 |
| `REF-02` | Apple 版本发布记录 | **iOS 26.6.2（Build `23G90`）** — 2026-09-08 发布（Apple Release Notes：蜂窝网络软件更新修复及安全更新） | 锁定目标系统版本号、Build 号、发布日期及继承 iOS 26.x 主线架构 |
| `REF-03` | Apple 系统点更新公开特性 | **iOS 26.1 / iOS 26.2 公开更新说明与媒体实测确认** | `Settings > Display & Brightness > Liquid Glass`（`Clear` / `Tinted` 切换）、`Settings > Camera > Lock Screen Swipe to Open Camera` 开关（26.1）；锁屏 Glass 时钟透明度滑块（26.2） |
| `REF-04` | WWDC25 官方议题 | **Session 219 — *Meet Liquid Glass***（Apple Developer Videos） | Liquid Glass 光学折射、动态高光、流体形变及 `Regular` / `Clear` 变体设计原则 |
| `REF-05` | WWDC25 官方议题 | **Session 356 — *Get to know the new design system***（Apple Developer Videos） | iOS 26 跨平台信息架构、同心圆角、组件尺寸与层级关系规范 |
| `REF-06` | WWDC25 官方议题 | **Session 284 — *Build a UIKit app with the new design***（Apple Developer Videos） | UIKit 控件材质迁移、`UIGlassEffect` 集成及 `UIDesignRequiresCompatibility` 兼容性机制 |
| `REF-07` | WWDC25 官方议题 | **Session 323 — *Build a SwiftUI app with the new design***（Apple Developer Videos） | SwiftUI `.glassEffect(_:in:)`、`GlassEffectContainer`、滚动边缘过渡与玻璃容器融合动画 |
| `REF-08` | Apple Developer Docs | **`UIGlassEffect` / `GlassEffectContainer` / `ConcentricRectangle` / `UIDesignRequiresCompatibility`** | UIKit 与 SwiftUI 玻璃效果 API、共享采样形变容器、同心圆角几何及兼容回退键语义 |
| `REF-09` | Apple Developer Docs & Tools | **WidgetKit (`WidgetRenderingMode`, `widgetAccentable(_:)`, `widgetAccentedRenderingMode(_:)`) & Icon Composer (`.icon`)** | 小组件 `.fullColor`/`.accented` 渲染环境适配与多图层 `.icon` 图标格式（支持 Light/Dark/Clear/Tinted） |
| `REF-10` | Apple HIG & 产品特性说明 | **Apple Human Interface Guidelines（Materials / Liquid Glass）与 iOS 26 锁屏/主屏公开特性** | 锁屏 Adaptive Time 拉伸与底部小组件下推停靠、Spatial Scenes 端侧 2D 深度视差、Haptic Touch 菜单与主屏 Spotlight 玻璃形态 |
