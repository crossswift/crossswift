# SwiftCompose

`SwiftCompose` 用 Swift 声明 Jetpack Compose Material 3 组件。平台负责测量、布局、动效、手势、排版、主题与无障碍。Swift 层负责应用状态、组件描述和事件处理。

## 应用入口

在目标源文件中导入框架并定义工厂。包含多个平台入口的工程按文件名区分，当前平台使用 `Entry.Android.swift`。每次挂载独立创建和持有应用状态，避免全局单例跨页面泄漏。

```swift
import SwiftCompose

func makeComposeSession() -> ComposeSession {
  ComposeSession { Text("Hello") }
}
```

原生组件采用 `Button`、`Text`、`Column` 等名称。发生同名冲突时使用 `SwiftCompose.Button`。同一棵树只能使用本框架的元素和修饰符。

用 `TextField(value:minLines:maxLines:onFocusChange:onValueChange:)` 渲染 Material 3 多行填充输入框。回车保留换行，`minLines` 至少为 1，`maxLines` 至少为最小行数。用 `FlowRow` 按可用宽度和 `maxItemsInEachRow` 排列子项，分别设置水平和垂直间距。尺寸修饰符 `width`、`height` 使用 dp，`aspectRatio` 接受正的宽高比。

## 目录与构建

- [Runtime](../Sources/SwiftCompose/Runtime) 提供 Swift 入口、元素和会话。[Generated](../Sources/SwiftCompose/Generated) 由 [生成器](../Tools/UICodegen/compose) 管理。这两个目录可以在没有移动 SDK 的主机上编译。
- [Android](../Sources/SwiftCompose/Android) 提供独立宿主、JNI 桥接和 Kotlin 分发器。宿主由 CrossXcodeBuild 构建时单独编译。
- [SwiftComposeBuilder](../Sources/CrossXcodeBuild/Android/SwiftComposeBuilder.swift) 按应用依赖生成 Gradle 工程和平台入口，调用上面的工厂。构建器不得识别应用的模型或示例名称。

## 日期与输入

`DatePicker(epochSeconds:enabled:)` 使用 UTC 日历日表示日期。默认可编辑，禁用后不提交日期事件。跨时区转换使用年月日字段。编辑事件使用严格递增的序号，受控值和生命周期遵循 [共享协议](ui-bridge.md)。

## 验证

运行 `swift test --filter 'SwiftComposeTests|NativeGalleryTests'`，再按 [Gallery 说明](../Examples/SwiftComposeGallery/README.md) 构建 Android 应用。在设备上检查目录、详情、返回、输入、弹层、主题和重复挂载。协议和生成检查见 [UI Bridge](ui-bridge.md)。
