# Clean-Room Theoretical Override Code Blueprint (`spec-code/`)

> **性质声明**：本目录中的所有 `.h` / `.m` 文件均为**纯理论架构代码蓝图（Clean-Room Specification Blueprint）**，用于将 `docs/04-restoration-spec.md` 中的 L1 材质回退、L2 几何度量不变量与 L3 最小视图/交互覆写契约表达为清晰、模块化的代码接口设计。
>
> - 本目录**不包含**任何越狱代码、系统注入器、dylib 加载器、签名绕过或私有二进制反编译内容。
> - 凡需在未来本地合法环境中通过 `tools/objc_header_diff.py` 实测确认的私有类名或 selector，均以 **`SPEC_SYMBOL_PLACEHOLDER`** 显式标注，不作未经核验的私有符号臆测。

## 模块结构

| 文件 | 对应规范条目 | 核心契约内容 |
| :--- | :--- | :--- |
| `include/RestorationConfig.h` | 全局基础 / §2.2 / §4.1 | iPhone 16（`393 × 852 pt`、`759 pt` 安全高度）五带布局预算、L1 材质配方参数表、锁屏夹紧常量与无障碍 P0/P1/P2 优先级仲裁结构 |
| `modules/MaterialOverrideSpec.m` | `MS-02`, `MS-03`, `MS-05`, `MS-07`, `MS-08`, `MS-10`, §4.1 | L1 材质与背景管线回退决策器（剥离 Liquid Glass 折射/高光，恢复高斯模糊 + 饱和度 + 扁平色调叠加，严格服从 `Reduce Transparency` / `Increase Contrast`） |
| `modules/HomeScreenLayoutSpec.m` | `MS-01`..`MS-04`, `MS-06`, `MS-12` | `Small`/`Large` 图标几何与 `~22.3%` 连续圆角、`.icon` 多层展平与 `Tinted` 映射、`WidgetKit` `.fullColor`/兜底底板契约、`Edit` 菜单与 `Customize` 面板模式过滤 |
| `modules/PosterBoardOverrideSpec.m` | `PB-01`..`PB-06`, §1.3 | 锁屏 `Adaptive Time` 夹紧（`y <= 205 pt`）、小组件顶部锚定（`y = 215..295 pt`，`gap >= 10 pt`）、`Spatial Scenes` 倾斜视差归零与静态景深遮罩回退、非破坏性 `PosterBoardServices` Schema 保护及 iOS 26.1 左滑相机开关仲裁 |
