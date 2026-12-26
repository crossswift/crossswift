# CrossSwift 技能包（Skills）

[English](./README.md) | 简体中文

用 [`xcodebuild`](xcodebuild/) 技能让编程助手检查或构建现有 Xcode 工程。支持 `.xcodeproj` 和 `.xcworkspace`，无需先改工程文件。

## 安装方式

```bash
npx skills add crossswift/crossswift
```

默认安装到当前项目。加 `-g` 可全局安装。

## 技能列表

安装后可以直接提出请求。

- “列出这个工作区里的 scheme，显示 Release 构建设置。”
- “用 CrossSwift 把这个工程打包成 Android APK。”

其他目标包括 Windows、Linux、WebAssembly 和 HarmonyOS。

## 目录结构

```text
skills/
└── xcodebuild/
    ├── SKILL.md
    └── references/
        └── platforms.md
```

## 权威来源

用 `swift run crossxcodebuild --help` 核对参数。实现见 [构建工具](../Sources/CrossXcodeBuild/)和 [CLI 入口](../Sources/CrossXcodeBuildCLI/)。
