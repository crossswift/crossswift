# SwiftArkUI

用 Swift 声明 ArkUI 组件、管理状态和处理事件。HarmonyOS 负责测量、布局、动效、手势、排版、主题和无障碍。

## 应用入口

在多平台工程中，把 HarmonyOS 的入口放在 `Entry.Harmony.swift`。

```swift
import SwiftArkUI

func makeArkUISession() -> ArkUISession {
  ArkUISession { Text("Hello") }
}
```

每次挂载都创建独立状态，避免页面间共享全局变量。组合视图可直接遵守 `SwiftArkUI.View`，使用 `SwiftArkUI.ViewBuilder`、`SwiftArkUI.State`、`SwiftArkUI.Binding` 编写 `var body: some View`，并可与现有 `any ArkUIElement` 会话混用；根视图必须产出单一根节点，多根节点会被显式诊断并中止会话。同一棵树只用 SwiftArkUI 的组件和修饰符。遇到重名时写全名，如 `SwiftArkUI.Button`。

- `width` 和 `height` 使用 vp，`aspectRatio` 必须大于零。
- `TextArea` 用 `maxLines` 限制行数。`onFocusChange` 报告焦点变化，`onChange` 返回包含换行的文本。
- `Flex(wrap: true, mainSpace: 8, crossSpace: 6)` 按可用宽度换行。

## 目录与构建

- [Runtime](../Sources/SwiftArkUI/Runtime) 管理入口、元素和会话。[Generated](../Sources/SwiftArkUI/Generated) 由[生成器](../Tools/UICodegen/arkui)维护。两者都能脱离移动 SDK 编译。
- [Harmony](../Sources/SwiftArkUI/Harmony) 包含宿主、N-API 桥接和 ArkTS 分发器。CrossXcodeBuild 单独编译宿主。
- [SwiftArkUIBuilder](../Sources/CrossXcodeBuild/Harmony/SwiftArkUIBuilder.swift) 根据依赖生成 Hvigor 工程和入口，再调用上面的工厂。构建逻辑不能依赖具体应用模型或示例名。

## 日期与输入

`DatePicker(epochSeconds:enabled:)` 按 UTC 日历日保存日期。跨时区时按年月日转换。默认可编辑，禁用后不发送日期事件。

编辑事件序号必须严格递增。受控值和生命周期遵循[共享协议](ui-bridge.md)。

## 验证

1. 运行 `swift test --filter 'SwiftArkUITests|NativeGalleryTests'`。
2. 按 [Gallery 说明](../Examples/SwiftArkUIGallery/README.md) 构建应用。
3. 在设备上检查目录、详情、返回、输入、弹层、主题和重复挂载。协议和生成检查见 [UI Bridge](ui-bridge.md)。
