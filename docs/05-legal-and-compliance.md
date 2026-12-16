# 05 — GitHub 合规与 Clean-Room 规范（Legal & Compliance）

由于本项目涉及对 Apple iOS 系统界面的架构研究与差异分析，为了避免版权侵权（DMCA 下架）或违反平台政策，所有贡献者（包括本地维护阶段）必须严格遵守以下规则。

---

## 1. 严禁提交至 GitHub 的内容

- 任何 Apple 官方或第三方渠道获取的 `.ipsw`、`.dmg`、`.aea`、`.img4` 固件包或系统镜像。
- 从固件中提取的任何 Mach-O 二进制、`dyld_shared_cache`、`.framework`、`.app`、`.dylib`、`.appex`。
- 从系统资源包（如 `Assets.car`）提取的图片、图标、壁纸、字体（`.otf` / `.ttf` / `.ttc`）、着色器（`.metallib`）或音频文件。
- 直接自动化 dump 并原样复制的大规模专有头文件集合或反编译伪代码全文。

---

## 2. 允许提交至 GitHub 的内容

- **架构文档与设计笔记**：用自己的语言总结的系统模块关系、流程图、布局度量与视觉参数规范。
- **差异对比矩阵**：记录特性级、交互级、视觉表现级的版本差异。
- **完全自研的分析辅助脚本**：不包含任何专有数据，仅由使用者在本地自行指定本地路径运行。
- **Clean-Room 原型代码**：完全使用公开的 SwiftUI / UIKit / CoreAnimation API 独立编写的演示与对比代码。

---

## 3. 提交前自检清单（Pre-Push Checklist）

每次执行 `git push` 到 GitHub 前，确认：

1. `git status` 中没有任何大体积二进制文件或系统资源文件。
2. `.gitignore` 未被意外削弱，本地临时分析目录（如 `local_work/`、`extracted/`）均已被忽略。
3. 文档与代码注释中未粘贴受版权保护的固件原始片段或机密资产。
