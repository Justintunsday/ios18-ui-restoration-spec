# IOS18ClassicUI — Clean-Room L1 Rollback Tweak (v0.1.0)

本目录为面向本地 `vphone`（`iOS 26.6.2` + `ElleKit` / rootless `/var/jb`）测试环境的 **Clean-Room Theos/Logos 插件 MVP**：

## v0.1.0 包含功能

1. **L1 Liquid Glass → 经典 iOS 18 `UIBlurEffect` 回退**
   - 仅 Hook 公开 UIKit 接口 `UIVisualEffectView`（`-initWithEffect:` / `-setEffect:`），动态识别 `UIGlassEffect` / `UIGlassContainerEffect` 并替换为经典系统高斯模糊 `UIBlurEffectStyleSystemMaterial`（严格服从 `Reduce Transparency` 与 `Increase Contrast` 无障碍 P0 优先级）。
   - 零硬编码私有符号偏移，不破坏 SpringBoard / PosterBoard 稳定性。
2. **安全开关（Kill Switch）**
   - 若需临时禁用而不卸载：`touch /var/mobile/Library/Preferences/com.ios18spec.disable` 后重启 SpringBoard。
3. **可选运行时符号探针（配合 `tools/objc_header_diff.py`）**
   - 默认关闭；在虚拟手机 SSH 内执行 `touch /var/mobile/Library/Preferences/com.ios18spec.probe` 后重启 SpringBoard，会将目标类族的 selector 清单导出到 `/tmp/ios18spec-SpringBoard-symbols.sym`，拷出到本地 `local_work/`（已被 `.gitignore` 忽略）即可直接喂给 `tools/objc_header_diff.py` 做精准版本对比。

## 编译与安装（GitHub Actions macOS 或 WSL2 + Theos）

```bash
# 方式 1（零本地环境配置，推荐）：直接用 GitHub Actions 免费 macOS Runner 自动编译出 .deb Artifact
# 方式 2（在已配置 Theos 的 WSL2 Linux 环境内）：
cd /mnt/c/Users/Lbh59/.gemini/antigravity/scratch/ios18-ui-restoration-spec/tweak
make package
```

生成的 rootless `.deb`（`packages/com.ios18spec.classicui_0.1.0_iphoneos-arm64.deb`）可通过 `vphone-windows` 的 `Phone > Jailbreak > Open SSH` 传进虚拟手机并以 `dpkg -i` 安装，随后执行 `killall -9 SpringBoard` 生效。
