# SwiftArkUI

`SwiftArkUI` 用 Swift 声明 ArkUI 组件。平台负责测量、布局、动效、手势、排版、主题与无障碍。Swift 层负责应用状态、组件描述和事件处理。

## 应用入口

在目标源文件中导入框架并定义工厂。包含多个平台入口的工程按文件名区分，当前平台使用 `Entry.Harmony.swift`。每次挂载独立创建和持有应用状态，避免全局单例跨页面泄漏。

```swift
import SwiftArkUI

func makeArkUISession() -> ArkUISession {
  ArkUISession { Text("Hello") }
}
```

原生组件采用 `Button`、`Text`、`Column` 等名称。发生同名冲突时使用 `SwiftArkUI.Button`。同一棵树只能使用本框架的元素和修饰符。

用 `TextArea` 编辑多行文本。可设置 `maxLines`，`onFocusChange` 接收获得和失去焦点的事件，`onChange` 回传包含换行符的文本。用 `Flex(wrap: true, mainSpace: 8, crossSpace: 6)` 按空间换行。尺寸修饰符 `width`、`height` 使用 vp，`aspectRatio` 接受正的宽高比。

## 目录与构建

- [Runtime](../Sources/SwiftArkUI/Runtime) 提供 Swift 入口、元素和会话。[Generated](../Sources/SwiftArkUI/Generated) 由 [生成器](../Tools/UICodegen/arkui) 管理。这两个目录可以在没有移动 SDK 的主机上编译。
- [Harmony](../Sources/SwiftArkUI/Harmony) 提供独立宿主、N-API 桥接和 ArkTS 分发器。宿主由 CrossXcodeBuild 构建时单独编译。
- [SwiftArkUIBuilder](../Sources/CrossXcodeBuild/Harmony/SwiftArkUIBuilder.swift) 按应用依赖生成 Hvigor 工程和平台入口，调用上面的工厂。构建器不得识别应用的模型或示例名称。

## 日期与输入

`DatePicker(epochSeconds:enabled:)` 使用 UTC 日历日表示日期。默认可编辑，禁用后不提交日期事件。跨时区转换使用年月日字段。编辑事件使用严格递增的序号，受控值和生命周期遵循 [共享协议](ui-bridge.md)。

## 验证

运行 `swift test --filter 'SwiftArkUITests|NativeGalleryTests'`，再按 [Gallery 说明](../Examples/SwiftArkUIGallery/README.md) 构建 HarmonyOS 应用。在设备上检查目录、详情、返回、输入、弹层、主题和重复挂载。协议和生成检查见 [UI Bridge](ui-bridge.md)。
