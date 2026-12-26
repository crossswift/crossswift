# CrossSwift Skills

English | [简体中文](./README-ZH.md)

Use the [`xcodebuild` skill](xcodebuild/) to inspect or build an existing `.xcodeproj` or `.xcworkspace` with [CrossSwift](../README.md).

## Installing

```bash
npx skills add crossswift/crossswift
```

Add `-g` for a global install. The default is the current project.

## Skills

Try these prompts.

- “List the workspace schemes and show the Release build settings.”
- “Build this project as an Android APK with CrossSwift.”

Other targets include Windows, Linux, WebAssembly, and HarmonyOS.

## Layout

```text
skills/
└── xcodebuild/
    ├── SKILL.md
    └── references/
        └── platforms.md
```

## Source of truth

Check flags with `swift run crossxcodebuild --help`. See the [builder](../Sources/CrossXcodeBuild/) and [CLI](../Sources/CrossXcodeBuildCLI/) for implementation details.
