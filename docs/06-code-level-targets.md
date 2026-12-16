# 06 — 代码级逆向靶点与调用链手册（Code-Level Targets & Windows Workflow）

> **合规与可信边界声明**：本文档严格遵守 `docs/05-legal-and-compliance.md`。文中列出的类前缀与历史类族名称均来自公开社区技术文档与既有 iOS 架构常识，作为用户在本地使用跨平台静态分析工具开展合法结构对照时的**检索锚点（Search Anchors）**；它们**并非**从 iOS 26.6.2 二进制中转储的已核验内部符号，凡涉及 iOS 26.6.2 实际类名变更、方法签名或偏移，均须由使用者在本地通过 `tools/objc_header_diff.py` 对合法未加密输入源实测核验。
>
> 本文档**不包含**任何加密破解、越狱漏洞、系统签名绕过或反编译源码全文。

---

## 1. Windows 跨平台静态分析工作流（无 macOS 方案）

在无 macOS 环境下，推进代码级 UI 架构对照的标准合规链路如下：

```mermaid
flowchart LR
    A["合法未加密符号/头文件来源<br/>(公开 Runtime Headers 索引 / 合法本地导出目录)"] --> B["本地隔离目录<br/>local_work/headers_18_5/ 与 local_work/headers_26_6_2/<br/>(已被 .gitignore 严格忽略)"]
    B --> C["tools/objc_header_diff.py<br/>(Windows 原生 Python 零依赖)"]
    C --> D["脱敏 Clean-Room 差异报告<br/>(仅含类增删统计、签名结构差异与 MS/PB 映射)"]
    D --> E["回填 docs/03 & spec-code/ 占位符<br/>(安全提交至 GitHub)"]
```

### 常用 Windows 跨平台静态分析辅助工具（仅用于合法未加密研究对象）

| 工具 | 平台支持 | 典型用途 |
| :--- | :--- | :--- |
| **Python 3 + `tools/objc_header_diff.py`** | Windows 原生 | 对比两版本 ObjC `@interface` 头文件目录或符号清单，自动按 `MS-*` / `PB-*` 归类输出 Clean-Room 报告 |
| **`ipsw` CLI** (`blacktop/ipsw`) | Windows `.exe` 原生 | 查看公开 IPSW 清单元数据；针对**未加密**本地 `dyld_shared_cache` 执行类列表与符号结构查询 |
| **Ghidra** | Windows 原生 (JDK) | 针对本地未加密 Mach-O 研究样本进行控制流阅读、交叉引用（XREF）追踪与布局/材质工厂调用链梳理 |

> **客观限制提醒**：iPhone 16（`iPhone17,3`）正式版 IPSW 的系统卷默认带有 Apple AEA 加密，本项目不研究也不实施任何加密绕过。如无合法本地未加密镜像，可先以公开 Runtime Headers 索引及 WWDC 公开 API 语义校验框架职责，待具备合法本地符号目录后再跑全量 Diff。

---

## 2. Main Screen 代码级靶点索引（`MS-01`–`MS-12`）

下表将 `docs/03-version-delta.md` 的全部主屏幕条目映射到核心私有框架、候选检索类前缀（历史 iOS 18 已知类族，**iOS 26.6.2 实际名称待本地核验**）以及重点追踪的调用链方向：

| 编号 | 模块 | 目标框架（优先排查） | 候选检索类族 / 符号前缀（待本地 Diff 核验） | 代码层重点追踪逻辑 |
| :--- | :--- | :--- | :--- | :--- |
| `MS-01` | 应用图标、自由网格与角标 | `SpringBoardHome` | `SBIconView`, `SBIconImageView`, `SBIconListView`, `SBIconListGridLayoutConfiguration`, `SBIconBadgeView`, `SBHIconImageAppearance` | 1. 外观模式枚举（定位 `Clear` 新增枚举值与 `Light`/`Dark`/`Tinted` 分支）<br>2. `.icon` 多层资产合成入口与图标掩码/连续圆角路径生成<br>3. `Small`/`Large` 尺寸切换与 4×6 网格布局度量计算 |
| `MS-02` | Dock 栏 | `SpringBoardHome`, `CoreMaterial`, `MaterialKit` | `SBDockView`, `SBDockIconListView`, `SBHighlightView`, `MTMaterialView` | 1. Dock 背景材质视图的实例化工厂（排查 `UIGlassEffect` / 新 Glass Backdrop 替换点）<br>2. Dock 胶囊高度、水平外边距、同心圆角与底部安全区（`34 pt`）偏移计算 |
| `MS-03` | 文件夹（Folder） | `SpringBoardHome`, `CoreMaterial` | `SBFolderIconImageView`, `SBFolderView`, `SBFolderBackgroundView`, `SBFloatyFolderView`, `SBFolderControllerAnimationContext` | 1. 未展开 3×3 缩略框底板材质<br>2. 展开后大容器材质与背后全屏高斯模糊遮罩的插入/透明度控制<br>3. 展开/收起过渡控制器（对比流体形变与传统缩放曲线） |
| `MS-04` | 主屏小组件与叠放 | `SpringBoardHome`, `ChronoServices`, `WidgetKit` | `SBHWidgetWrapperViewController`, `SBHWidgetStackViewController`, `CHSWidgetHost`, `CHSWidgetRenderScheme` | 1. 宿主向小组件下发 `WidgetRenderingMode`（`.fullColor` vs `.accented`）的决策入口<br>2. 透明/去饱和模式下兜底底板视图（Backdrop）的挂载位置<br>3. 确认 iOS 18 角标拖拽缩放手柄控制器与边界约束 |
| `MS-05` | 搜索胶囊与分页指示器 | `SpringBoardHome`, `CoreMaterial` | `SBIconListPageControl`, `SBHSearchAffordance`, `SBHPageManagement*` | 1. 搜索胶囊与圆点条互斥切换状态机<br>2. 胶囊背景材质与高度/垂直锚点约束 |
| `MS-06` | 编辑抖动与自定义面板 | `SpringBoardHome` | `SBHRootFolderVisualConfiguration`, `SBHIconEditingSettings`, `SBHHomeScreenCustomization*`, `SBHPageManagementViewController` | 1. 左上角 `Edit` 菜单项构造列表（定位 `Edit Wallpaper` 新增 Action 与既有 3 项入口）<br>2. 底部 `Customize` 面板模式选择器（定位 `Clear` 选项与 `Wallpaper Dimming` 开关） |
| `MS-07` | 长按快捷菜单（Context Menu） | `SpringBoardHome`, `UIKitCore` | `SBIconView` (context menu delegate), `SBHWidgetConfigurationInteraction`, `_UIContextMenuContainerView`, `_UIContextMenuPlatterTransitionView` | 1. 长按聚焦时的全屏背景模糊/暗化视图挂载与 alpha 曲线<br>2. 菜单项布局对齐方式与顶部图标-小组件尺寸切换行容器 |
| `MS-08` | App 资源库（App Library） | `SpringBoardHome`, `CoreMaterial` | `SBHLibraryViewController`, `SBHLibraryCategoryPodBackgroundView`, `SBHLibraryCategoryFolderView`, `SBHLibrarySearchController` | 1. 2 列 `3+4` 分类大卡片的背景材质工厂与壁纸偏色采样开关<br>2. 点击 2×2 缩略格展开子网格的过渡动画及 A–Z 列表切换 |
| `MS-09` | 今日视图（Today View） | `SpringBoardHome`, `SpringBoard` | `SBTodayViewController`, `SBHTodayViewController`, `SBHWidgetWrapperViewController` | 1. 负一屏容器底板模糊与小组件卡片材质继承链路<br>2. 底部「编辑」按钮胶囊材质 |
| `MS-10` | 主屏下拉 Spotlight 搜索 | `SpotlightUI`, `SpotlightUIInternal`, `SpringBoard` | `SPUIRemoteSearchViewController`, `SPUISearchHeader`, `SPUINavigationBar`, `SBSearchBackdropView` | 1. 下拉手势进度（progress `0..1`）驱动全屏模糊半径与遮罩透明度的映射曲线<br>2. 搜索框胶囊与结果分组卡片材质工厂 |
| `MS-11` | 小组件库（Widget Gallery） | `SpringBoardHome`, `ChronoServices` | `SBHAddWidgetSheetViewController`, `SBHAddWidgetDetailSheetViewController`, `SBHWidgetSearchController` | 1. 半屏 Sheet 背景材质与阴影<br>2. 预览卡片渲染模式同步（屏蔽 `Clear` 预览、强制标准样式） |
| `MS-12` | 主屏转场动效 | `SpringBoard`, `SpringBoardHome`, `UIKitCore` | `SBIconZoomAnimator`, `SBCenterAppIconZoomAnimator`, `SBFolderZoomSettings`, `SBHScaleZoomSettings` | 1. App 启动/返回图标缩放弹簧参数（`response` / `dampingRatio`）<br>2. 过渡期背景模糊视图与玻璃形变容器的启用判定 |

---

## 3. PosterBoard 与 CoverSheet 代码级靶点索引（`PB-01`–`PB-06`）

| 编号 | 模块 | 目标框架（优先排查） | 候选检索类族 / 符号前缀（待本地 Diff 核验） | 代码层重点追踪逻辑 |
| :--- | :--- | :--- | :--- | :--- |
| `PB-01` | 锁屏时钟排版 | `CoverSheet`, `PosterKit`, `PaperBoardUI` | `CSProminentTimeView`, `CSProminentLayoutController`, `PRPosterTitleStyleConfiguration`, `PRTimeFontConfiguration` | 1. `Adaptive Time` 纵向拉伸高度计算与边界框约束（目标夹紧至 `y ≤ 205 pt`）<br>2. `Glass` 时钟材质枚举与 iOS 26.2 透明度滑块参数读取入口 |
| `PB-02` | 景深效果与 Spatial Scenes | `PaperBoardUI`, `PosterKit`, `PosterBoard` | `PBUIPosterViewController`, `PBUIWallpaperParallaxSettings`, `PRPosterRenderingConfiguration`, `PBUIDepthEffect*` | 1. 陀螺仪/加速度计姿态数据向倾斜视差变换矩阵的注入点（定位归零/钳制位置）<br>2. 前景主体分割遮罩（Subject Mask）与时钟图层的 Z-order 合成逻辑 |
| `PB-03` | 锁屏小组件、快捷按钮与通知 | `CoverSheet`, `SpringBoardFoundation` | `CSProminentLayoutController`, `CSQuickActionsView`, `CSQuickActionsButton`, `CSNotificationAdjunctListViewController`, `CSCoverSheetViewController` | 1. 锁屏小组件容器从顶部（`y ≈ 215–295 pt`）被下推至底部 Docked 区域的条件分支<br>2. 底部快捷圆钮材质与通知堆叠卡片材质<br>3. 左滑开启相机手势识别器与 iOS 26.1 系统开关读取点 |
| `PB-04` | Poster 切换画廊（Gallery） | `PosterBoard`, `PosterBoardServices` | `PBFPosterGalleryViewController`, `PBFPosterSwitcherViewController`, `PBFPosterSnapshotController` | 1. 画廊横向卡片轮播布局与缩略图静态/视差预览模式开关<br>2. 焦点模式绑定条与底部操作栏材质 |
| `PB-05` | Poster 编辑器（Editor） | `PosterBoard`, `PosterKit` | `PREditorRootViewController`, `PREditorTitleViewControllerCoordinator`, `PREditorColorPickerViewController`, `PREditorLookSwitchingComplication*` | 1. 时钟右下角拉伸拖拽手柄视图的可见性与手势挂载<br>2. `Glass` 透明度滑块与 `Spatial Scenes` 开关控件在编辑器中的映射逻辑<br>3. 确保写回 `PosterBoardServices` 时不破坏 iOS 26 原始配置 Schema |
| `PB-06` | 锁屏→主屏解锁过渡 | `CoverSheet`, `PaperBoardUI`, `SpringBoardFoundation` | `CSCoverSheetTransitionSettings`, `PBUIWallpaperViewController`, `SBFWallpaperView`, `SBFHomeScreenWallpaper*` | 1. 解锁手势启动瞬间的视差归位（Parallax Settle）插值器<br>2. 壁纸由锁屏态向主屏高斯模糊/调暗（Wallpaper Dimming）过渡与 Legibility 对比度广播 |

---

## 4. 关键共享底层与跨进程边界排查清单

在本地对比两个版本的符号差异时，以下 4 条跨模块边界决定还原方案能否在不破坏稳定性的前提下成立：

1. **材质统一抽象层（`CoreMaterial` / `MaterialKit` / `UIKitCore`）**
   - 优先确认 iOS 26.6.2 中 `SpringBoardHome` 与 `CoverSheet` 是直接构造新的 `UIGlassEffect` 视图，还是通过 `MTMaterialView` 新增的 Liquid Glass Recipe 路由。若为统一工厂路由，则 L1 材质回退可极大收敛覆写面。
2. **无障碍与系统显示设置优先级钩子（`UIKitCore` / `Accessibility`）**
   - 排查 `UIAccessibilityIsReduceTransparencyEnabled()`、`UIAccessibilityDarkerSystemColorsEnabled()`、`UIAccessibilityIsReduceMotionEnabled()` 以及 iOS 26.1 新增 `Liquid Glass`（`Clear`/`Tinted`）偏好的读取位置，确保遵守 `docs/04-restoration-spec.md` §4.1 仲裁矩阵。
3. **Poster 元数据持久化边界（`PosterBoardServices`）**
   - 排查编码/解码层（`NSSecureCoding` / Codable 配置对象）中新增的 `Adaptive Time`、时钟透明度、`Spatial Scenes` 字段，确保任何理论覆写仅发生在**视图布局与渲染读取侧**，绝不改动磁盘持久化结构。
4. **小组件渲染环境传递边界（`ChronoServices` ↔ `SpringBoardHome`）**
   - 排查宿主进程向 `WidgetKit` 扩展传递渲染配置（`.fullColor` / `.accented` / desaturated）的协议对象，验证 §2.3 兜底底板注入是否可完全在宿主包装视图层完成而不影响扩展进程存活。

---

## 5. 如何与 `tools/` 及 `spec-code/` 联动

1. 在本地合法获得两版本头文件/符号目录后，运行：
   ```powershell
   python tools/objc_header_diff.py --source local_work/headers_18_5 --target local_work/headers_26_6_2 --out-md local_work/diff_report.md
   ```
2. 审阅生成的脱敏差异摘要，核验上表中的候选类族与实际方法签名变化。
3. 将经核验的公开安全级摘要更新至 `docs/03-version-delta.md`，并对照 `spec-code/` 中的 `SPEC_SYMBOL_PLACEHOLDER` 注释完成架构对齐（严禁提交任何原始 dump 文件或反编译代码）。
