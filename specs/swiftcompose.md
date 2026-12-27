# SwiftCompose

用 Swift 声明 Jetpack Compose Material 3 组件、管理状态和处理事件。Android 负责测量、布局、动效、手势、排版、主题和无障碍。

## 应用入口

在多平台工程中，把 Android 的入口放在 `Entry.Android.swift`。

```swift
import SwiftCompose

func makeComposeSession() -> ComposeSession {
  ComposeSession { Text("Hello") }
}
```

每次挂载都创建独立状态，避免页面间共享全局变量。组合视图可直接遵守 `SwiftCompose.View`，使用 `SwiftCompose.ViewBuilder`、`SwiftCompose.State`、`SwiftCompose.Binding` 编写 `var body: some View`，并可与现有 `any ComposeElement` 会话混用；根视图必须产出单一根节点，多根节点会被显式诊断并中止会话。同一棵树只用 SwiftCompose 的组件和修饰符。遇到重名时写全名，如 `SwiftCompose.Button`。

- `width` 和 `height` 使用 dp，`aspectRatio` 必须大于零。
- `TextField(value:minLines:maxLines:onFocusChange:onValueChange:)` 保留换行。`minLines` 至少为 1，`maxLines` 不能小于它。
- `FlowRow` 按可用宽度换行。用 `maxItemsInEachRow` 限制每行项数，行列间距可分别设置。

## 目录与构建

- [Runtime](../Sources/SwiftCompose/Runtime) 管理入口、元素和会话。[Generated](../Sources/SwiftCompose/Generated) 由[生成器](../Tools/UICodegen/compose)维护。两者都能脱离移动 SDK 编译。
- [Android](../Sources/SwiftCompose/Android) 包含宿主、JNI 桥接和 Kotlin 分发器。CrossXcodeBuild 单独编译宿主。
- [SwiftComposeBuilder](../Sources/CrossXcodeBuild/Android/SwiftComposeBuilder.swift) 根据依赖生成 Gradle 工程和入口，再调用上面的工厂。构建逻辑不能依赖具体应用模型或示例名。

## 日期与输入

`DatePicker(epochSeconds:enabled:)` 按 UTC 日历日保存日期。跨时区时按年月日转换。默认可编辑，禁用后不发送日期事件。

编辑事件序号必须严格递增。受控值和生命周期遵循[共享协议](ui-bridge.md)。

## 验证

1. 运行 `swift test --filter 'SwiftComposeTests|NativeGalleryTests'`。
2. 按 [Gallery 说明](../Examples/SwiftComposeGallery/README.md) 构建应用。
3. 在设备上检查目录、详情、返回、输入、弹层、主题和重复挂载。协议和生成检查见 [UI Bridge](ui-bridge.md)。
