# antiglass

当前预发布版为 `v0.10.59-alpha.1`。包管理器显示名称为 `antiglass`，包标识仍为 `com.ios18spec.classicui`。注入文件、图标目录和构建产物沿用原有名称。

本目录使用 Theos 和 ElleKit 构建 roothide 插件。目标系统、当前版本和实测范围见[项目说明](../README.md)。

## 代码入口

- [Tweak.x](Tweak.x) 保留 Logos Hook 和各进程的初始化顺序。控制中心组只在 SpringBoard 加载。
- [ControlCenter.h](ControlCenter.h) 集中管理控制中心的材质创建与回收、媒体会话、滑块圆角和编辑按钮底板。它依赖 Tweak.x 中已声明的共享类型和开关，由同一编译单元引入。参见[控制中心实测记录](../docs/control-center-58.md)。
- [FlatStack.h](FlatStack.h) 负责 CoreUI 图标图层处理。
- [IOS18ClassicUI.plist](IOS18ClassicUI.plist) 定义注入范围。[control](control) 保存软件包版本和依赖信息。

## 构建与停用

使用[现有 GitHub Actions 工作流](../.github/workflows/build-tweak.yml)构建。工作流验证打包后的 arm64e CPU subtype 为 `0x80000002`，成功后可下载 `IOS18ClassicUI-roothide-deb`。

插件初始化时检查目标进程可见的 `/private/var/tmp/ios18spec.disable`。临时停用时创建该标记并重启相应进程。恢复时移除标记并重启相应进程。roothide 环境中请核对 SSH 与目标进程看到的路径。
