---
title: "直接编译未修改的 Xcode 工程到桌面、移动与 WebAssembly"
description: "了解 crossxcodebuild 如何解析 project.pbxproj、.xcconfig、SwiftPM 依赖、.xcassets 与 .xcstrings 并输出全平台原生产物。"
date: "2026-12-25"
author: "CrossSwift Team"
tags: [crossxcodebuild, Xcode, 实践指南]
---

大多数跨平台框架都要求开发者放弃 `.xcodeproj`，改用一套全新的工程描述与构建工具。**`crossxcodebuild`** 选择了相反的思路：继续将你的 Xcode 工程作为唯一事实来源。

## 熟悉的命令行参数，面向全平台目标

`crossxcodebuild` 实现了 Apple `xcodebuild` 的核心子集：

```bash
# 以 JSON 格式列出工程 scheme
crossxcodebuild -list -json -project MyApp.xcodeproj

# 查看 WebAssembly 目标解析后的构建配置
crossxcodebuild -showBuildSettings -json \
  -project MyApp.xcodeproj -scheme MyApp \
  -configuration Release -destination generic/platform=Wasm \
  -derivedDataPath build
```

在底层，`CrossXcodeBuild` 会解析 `project.pbxproj`、`.xcconfig`、`Package.resolved` 和 `Info.plist`，为当前目标适配 SwiftPM 依赖，并将 `.xcassets` 资源目录与 `.xcstrings` 多语言文件编译打包到产物中。

## 用 `-destination` 切换输出平台

- **Windows**：输出 `<ProductName>.exe`、运行时 DLL、`Resources/` 与应用图标。
- **Linux**：生成原生 GTK 4 可执行文件、桌面启动器与图标资源。
- **WebAssembly（`generic/platform=Wasm`）**：输出纯静态站点，或使用 `dev` 动作启动热重载服务。
- **Android（`generic/platform=Android`）**：交叉编译原生 `.so` 并调用 Gradle 生成 Jetpack Compose APK。
- **HarmonyOS（`generic/platform=HarmonyOS`）**：生成 ArkUI Stage 工程，安装 DevEco Studio 后还可直接打包 `.hap`。

更多环境准备与命令行选项请参考[构建与目标平台文档](/zh/docs/building)和[智能体技能包](/zh/docs/skills)。
