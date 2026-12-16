# Local Analysis Tools (Windows / Cross-Platform)

本目录存放**完全自研、零第三方重依赖**的本地结构分析工具，均可在 **Windows PowerShell** 直接运行（仅依赖 Python 3.8+ 标准库）。

> **合规要求（`docs/05-legal-and-compliance.md`）**：本目录及整个 Git 仓库禁止存放任何 Apple 固件包、提取出的二进制文件、完整 dump 头文件或受版权保护的资源。所有待分析目录必须放在被 `.gitignore` 忽略的 `local_work/` 路径下。

---

## `objc_header_diff.py` — Clean-Room ObjC 头文件 / 符号结构 Diff 工具

### 功能概述
- 支持解析标准 Objective-C 头文件（`.h`：`@interface` / `@protocol` / `@property` / `-` & `+` 方法 / ivar 数量）与纯文本符号清单（`.txt` / `.sym`：`-[Class selector:]` / `+[Class selector]`）。
- 自动将类变更映射到本项目规范编号（`MS-01`–`MS-12`、`PB-01`–`PB-06` 与 `L1-MAT`）。
- 内置合规守卫：若输入目录中混入 `.ipsw` / `.dmg` / `.dylib` / `.car` 等二进制文件将直接中止报错。
- 仅输出脱敏后的结构变更统计与 selector 差异摘要（Markdown + JSON），不输出原始头文件正文或反编译内容。

### Windows PowerShell 使用示例

> 提示：若 Windows 中 `python` 指向 Microsoft Store 别名，请使用内置 Python Launcher `py`（如下方命令所示）。

```powershell
# 1. 运行内置合成样例单元测试（无需本地固件即可验证工具链正常）
py -m unittest discover -s tools -p "test_*.py" -v

# 2. 对本地合法导出的两版本头文件/符号目录执行对比（local_work/ 已被 .gitignore 忽略）
py tools/objc_header_diff.py `
  --source local_work/headers_18_5 `
  --target local_work/headers_26_6_2 `
  --out-md local_work/diff_18_5_vs_26_6_2.md `
  --out-json local_work/diff_18_5_vs_26_6_2.json

# 3. 仅过滤指定框架
py tools/objc_header_diff.py `
  --source local_work/headers_18_5 `
  --target local_work/headers_26_6_2 `
  --frameworks SpringBoardHome CoreMaterial CoverSheet PosterKit PaperBoardUI `
  --out-md local_work/diff_focused.md
```
