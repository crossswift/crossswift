# Gallery 对照与验收

目标是从一个具体的 View 状态出发，定位外观、布局或交互差异，修复 CrossSwift 运行时，再回到原页面检查。每轮保留原图、环境信息、采集结果和未通过项。

| 参照 | 目标 | 范围 |
| --- | --- | --- |
| 系统 SwiftUI 的 DesktopUIGallery，macOS 27 | Windows、Linux、鸿蒙 PC | 外观、几何、绘制、交互均要求一致。平台限制逐项举证 |
| 系统 SwiftUI 的 MobileUIGallery，iOS 27 | Linux、鸿蒙手机 | 主要布局、视觉层级、状态与交互。排除液态玻璃，其余效果仍需验证 |

## 桌面采集后端

新采集应使用与 CI 一致的同级目录 `../nativeapi` 的 [NativeAPI 0b96573c](https://github.com/libnativeapi/nativeapi/commit/0b96573c72f8a22f29b1759c40db385bd4671182)，其中 `core` 子模块为 [9744502c](https://github.com/libnativeapi/nativeapi-core/commit/9744502c11166d60c1c106fe7f3abb3b6a56c874)。更新 NativeAPI 后运行 `git -C ../nativeapi submodule update --init core`。仅更新 Swift 绑定会漏掉 WinUI 3 和 GTK 4 的渲染与截图修复。

Windows 验收 WinUI 3 时，在运行 ProbeApp 的 PowerShell 中设置 `$env:PARITY_VIEW_BACKEND = "winui3"`。构建时也需启用 WinUI 3 并安装对应 SDK。单独复现 Win32 用 `native`，Linux 的 `native` 对应 GTK。未指定时沿用 NativeAPI 默认设置。

ProbeApp 在开窗前请求指定后端，并在采集时核对挂载结果。后端不符时停止本次采集。每个 PNG 旁的 `*-host.json` 记录请求后端、实际后端、焦点、缩放和截图来源。系统颜色快照可用时还会记录窗口激活状态、高对比度和实际明暗模式。与 Gallery 清单中的模拟激活状态分开核对。

### 桌面真实窗口焦点与激活态采集

`DesktopShapeProbe` 默认保持非激活窗口行为（`showInactive()`）：未设置 `PARITY_REAL_FOCUS=1` 时，`--window-activity inactive`（或省略）输出真实非激活态（`host-inactive-window`，`isSimulated: false`），`--window-activity active` 仍沿用旧版模拟模式（注入 `.environment(\.controlActiveState, .key)`，清单记为 `simulated-control-active-state`、`isSimulated: true`）。

- **真实原生激活态采集**：显式设置 `PARITY_REAL_FOCUS=1` 并配合 `--window-activity active`（或 `PARITY_WINDOW_ACTIVITY=active`）。探针允许窗口激活、调用原生显示与聚焦方法并等待 `window.isFocused == true`，在每帧 `directSnapshot` 前后持续校验 `window.isFocused == true`（不允许静默回退到平台截屏），不注入 `controlActiveState` 覆盖，清单写入 `mode: "host-foreground"`、`effective: "active"`、`isSimulated: false`。
- **真实原生非激活态校验**：设置 `PARITY_REAL_FOCUS=1` 且 `--window-activity inactive`（或省略）时，同样要求每帧走 `directSnapshot` 并保持 `window.isFocused == false`，清单写入 `mode: "host-inactive-window"`、`effective: "inactive"`、`isSimulated: false`。
- **同窗口焦点循环测试（`inactive -> active -> inactive`）**：设置 `PARITY_FOCUS_CYCLE=1` 对单个真实原生窗口依次采集 `inactive`、`active` 与 `inactive-after` 三阶段各三帧 `directSnapshot`、清单与诊断（若单窗口桌面环境中 `window.blur()` 无法释放焦点，自动创建不重叠的临时辅助焦点窗口承接焦点并在结束后关闭），并输出 `<stem>-focus-cycle.json` 记录三阶段焦点、运行时 `desktopWindowActive` 与逐像素变化数。不可与 `PARITY_INTERACTION_SECONDS` 同时使用。

```powershell
# Windows (WinUI 3) 真实激活态 / 真实非激活态 / 同窗口焦点循环
$env:PARITY_VIEW_BACKEND = "winui3"
$env:CROSS_SWIFTUI_APPEARANCE = "macOS27"

$env:PARITY_REAL_FOCUS = "1"
& $probe gallery desktop-buttons-light --window-activity active
& $probe gallery desktop-buttons-light --window-activity inactive
Remove-Item Env:PARITY_REAL_FOCUS

$env:PARITY_FOCUS_CYCLE = "1"
& $probe gallery desktop-buttons-light
Remove-Item Env:PARITY_FOCUS_CYCLE
```

```sh
# Linux (GTK4) 真实激活态 / 真实非激活态 / 同窗口焦点循环
PARITY_VIEW_BACKEND=native CROSS_SWIFTUI_APPEARANCE=macOS27 PARITY_REAL_FOCUS=1 \
  "$probe" gallery desktop-buttons-light --window-activity active

PARITY_VIEW_BACKEND=native CROSS_SWIFTUI_APPEARANCE=macOS27 PARITY_REAL_FOCUS=1 \
  "$probe" gallery desktop-buttons-light --window-activity inactive

PARITY_VIEW_BACKEND=native CROSS_SWIFTUI_APPEARANCE=macOS27 PARITY_FOCUS_CYCLE=1 \
  "$probe" gallery desktop-buttons-light
```

优先使用 NativeAPI 直接截图，校验后端、倍率、尺寸与画面内容。后端不支持、调度器不可用、快照失败、超时或返回纯色时，探针可以改用平台采集，`capture` 记为 `platform`，并在有具体原因时写入 `captureFallbackReason`。权限拒绝、尺寸或后端不匹配会中止采集。Windows 只读经过遮挡检查的可见客户区，GTK 复用挂载窗口的 GSK 渲染器。截图路径回退与渲染后端回退是两个独立指标。

### 逐控件诊断

每张图表在第一帧前导出一份 `<page>-diagnostics.json`。交互小样分别输出 `*-before-diagnostics.json` 和 `*-after-diagnostics.json`。从对应 `*-host.json` 的 `controlDiagnosticsFile` 找到报告，用 `pid` 核对测试进程。诊断只描述采样时刻，三帧稳定性仍需用原始 PNG 验证。

```swift
let report = try ControlDiagnosticsReport.decode(from: Data(contentsOf: url))
try report.validate()
print(report.summary)
```

- 先检查后端回退和诊断有效性，再按 `nodeID` 查看请求与实际位置、可见区域、裁切和字体匹配。节点 ID 用于同次挂载，跨平台配对仍使用 Gallery 的样本 ID。
- 安全输入框省略敏感文字几何。系统报告的字重可能被合并到可用字体，需配合相同字号的实际像素核对。文字截断标记是排查线索，需回看图像。
- 在 Windows App SDK 1.6 上，WinUI 3 报告圆角裁切为 `approximate` 时，叠加 XAML 矩形裁切与合成层圆角裁切可能导致进程退出。CrossSwift 对该组合保留矩形边界裁切。Canvas 绘制自身的圆角路径，子内容边缘仍可能呈直角。复测应包含 `desktop-text-inputs-light`、`desktop-layout-interactive-light` 和 `desktop-composition-light`。

### 核对宿主采集证据（`host-evidence`）

对单页采集产物运行 `host-evidence`，直接按 `<page-prefix>` 读取同前缀的 `<prefix>-screen-{0,1,2}-host.json` 与 `<prefix>-diagnostics.json`（若存在同前缀 `<prefix>-manifest.json` 则附带读取 `windowActivity`），不跟随元数据中记录的任何文件路径，且拒绝符号链接。

```sh
swift run crossuiparity gallery host-evidence captures/win/desktop-buttons-light > host-evidence.json
```

- 逐帧报告请求与实际渲染后端、焦点、缩放倍率、后端回退、截图是否成功、帧就绪通知结果（区分 `ready`、`unsupported`、`missing`、`timeout` 与确认 `failed`）、诊断有效性与控件诊断汇总，并保留真实激活态（`real`）、模拟激活态（`simulated`）与缺失（`missing`）的区分。
- 三帧之间 `pid`、请求或实际渲染后端、缩放倍率、焦点不一致时判为不通过。
- 任一帧采集失败、后端回退、渲染后端不匹配、诊断无效，或帧就绪通知确认失败或超时时判为不通过。
- 三帧之间 `sourceRevision` 不一致，或 `sourceRevision`、`os`、`frameCapture` 等元数据存在部分缺失、部分存在的混用情况时判为不通过。
- 必需文件缺失、遇到符号链接或 JSON 与字段结构非法时直接报错终止。
- 探针在 `*-host.json` 中记录操作系统元数据（不含主机名、用户名或敏感环境变量）；如需记录源码修订，可在采集时显式设置 `PARITY_SOURCE_REVISION` 为 7 到 40 位十六进制 Git SHA（不自动猜测或调用外部命令，非法值会中止采集）。
- `host-evidence` 仅校验宿主元数据与控件诊断，不据此推断像素稳定性、视觉一致性或交互行为（报告中 `scope.pixelStabilityVerified`、`scope.visualParityVerified`、`scope.behaviorVerified` 恒为 `false`）。
- 退出码 `0` 表示三帧宿主元数据与控件诊断完整、一致且通过校验；退出码 `1` 表示文件可读但存在一致性、采集失败、后端回退、诊断无效或帧就绪失败等问题；退出码 `2` 表示命令行参数错误、必需文件缺失、遇到符号链接或 JSON 与结构非法。

### 按预期环境放行与逐格验收

先固定构建输入和验收策略，再采一页。只有 `preflight` 返回 0 才放行同一主机的剩余页面。每页的 `accept` 都会重新执行预检。换构建、后端、倍率或焦点模式后要重做预检。WinUI 3 对应 `windows`、`winUi3` 和 `WinUI3`，Linux 对应 `linux`、`native` 和 `GTK4`。Win32 不参与这组验收。

构建端将下列值传给 DesktopShapeProbe，同时独立写入策略。不能从待测页面反填预期值。

| 环境变量 | 策略字段 | 取值 |
| --- | --- | --- |
| `PARITY_SOURCE_REVISION` | `sourceRevision` | CrossSwift 完整提交 SHA |
| `PARITY_NATIVEAPI_REVISION` | `build.nativeAPIRevision` | NativeAPI 完整提交 SHA |
| `PARITY_CORE_REVISION` | `build.coreRevision` | core 完整提交 SHA |
| `PARITY_SOURCE_SHA256` | `build.sourceSHA256` | 实际同步的源码快照摘要 |
| `PARITY_BINARY_SHA256` | `build.binarySHA256` | 当前平台探针可执行文件的 SHA-256 |
| `PARITY_TEXT_EVIDENCE=1` | 按需启用 | 仅用于可公开的静态标签样本，单独写入 `-text.json`，默认关闭 |

摘要统一用小写十六进制。源码快照可按相对路径的 UTF-8 字典序，逐个拼接路径、一个零字节、文件的 32 字节 SHA-256，再对拼接结果求 SHA-256。提交号和构建摘要由构建端提供，CLI 比对独立固定的值，不能证明构建主机本身可信。新宿主文件为 v2。无版本且三帧均缺少 `captureSucceeded` 的历史数据可读，状态为 `unknown`，不会通过预检。v2 缺失该字段、版本混用、文件缺失或格式非法会报错。

在 UIParity 包目录中，为每页生成一份策略。下面的示例用 jq 组装 Windows 浅色文字页策略，倍率按目标机器调整。Linux 用 `linux`、`native` 和实测目标倍率。真实焦点对照保持 `allowSimulatedReference=false`。仅对静态外观基准可明确允许模拟的 Apple 参考图。被测窗口始终要求真实焦点。

```sh
jq -n --slurpfile rules Profiles/text-tail.json '{
  schemaVersion:1, pageID:"desktop-text-tail-light", platform:"windows", backend:"winUi3", appearance:"light",
  activity:"inactive", scale:1.5, centerPt:1, allowSimulatedReference:false,
  sourceRevision:env.PARITY_SOURCE_REVISION,
  build:{nativeAPIRevision:env.PARITY_NATIVEAPI_REVISION,coreRevision:env.PARITY_CORE_REVISION,
         sourceSHA256:env.PARITY_SOURCE_SHA256,binarySHA256:env.PARITY_BINARY_SHA256},
  samples:$rules[0]
}' > policy.json
target=captures/win/desktop-text-tail-light
reference=captures/mac/desktop-text-tail-light
swift run crossuiparity gallery preflight "$target" policy.json > preflight.json &&
  swift run crossuiparity gallery accept "$reference" "$target" policy.json > acceptance.json
```

- 策略可加 `referenceHashes`，含 `manifest`、`frame0`、`frame1`、`frame2` 的 SHA-256，固定离线基准。报告的 `hashes` 保留两侧清单和三帧、目标三份宿主数据、控件诊断、可选文字和策略文件摘要。按平台固定同一组构建值，逐页检查 `buildStatus`。只有 `matched` 可纳入该构建，`mixed`、`unknown`、`different-build` 分开列出。
- `preflight` 要求三帧直接截图、像素稳定、系统与后端匹配、窗口焦点和颜色激活态一致、外观和倍率符合策略。帧通知为 `unsupported` 时仍检查三帧像素。通知失败、超时或缺失会阻断。真实焦点循环按三个前缀分别运行，依次使用 `inactive`、`active`、`inactive`。
- `accept` 以目标减基准报告有符号偏差。所有单元按横纵中心各自的绝对值检查 `centerPt`。策略中的 `samples` 按样本 ID 覆盖中心容差，还可指定 `widthPt`、`heightPt`、代表色最大通道差 `representativeColor`、`lineCenterPt`、前景行带数 `visibleBands`、`expectedLineCount`、`expectedText` 和 `shortened`。只测中心可使用空的 `samples`。严格像素结果单列，跨倍率为 `skipped-scale-mismatch`，保留原有 `gallery compare` 行为。
- 行带由前景像素提取，空行不产生行带。为多行规则指定 `visibleBands` 可识别粘连。缺行、无法匹配或标签不唯一时，相应结论为 `unverified`。首末基线和字重取自控件诊断。字符数按 Swift Character 计算。仅当显式换行、原生行数与前景带一致时，`submittedLineRanges` 给出提交文本的零基字素区间与省略号下标，自动折行保持未知。`layoutPrefixCharacters` 为框架提交的尾截断文本去掉末尾省略号后的字符数。原生排版仍可能二次裁剪，不能据此推断屏幕上每个字形的可见范围。`truncationFlagConflict` 单列框架与原生标记冲突，不自动判定漏字。
- 退出码 0 表示请求的检查通过，1 表示策略未满足或存在未验证项，2 表示输入或调用错误。历史数据即使阻断预检，仍可用 `accept` 从原图重算可用指标。按 `blockers`、`counts` 与单项的 `failed`、`unverified`、`notRequested` 区分范围。预检通过不代表视觉验收通过。

## 先选状态，再选主机

[GalleryInventory.standard](Sources/UIParity/GalleryInventory.swift) 记录源码文件、View、初始状态、交互步骤、目标与排除项。计划项和小样是多对多的关系。一个 Picker 可以拆成多个选中值和禁用状态。即便它们都能截图，也不能由此证明弹出菜单、选择写回或键盘操作正确。

- 在 [ProbeApp](Examples/ProbeApp) 的 `Gallery/Groups` 增加独立的 SwiftUI 小样。给每个小样稳定的 `id`，用 `planIDs` 标注对应的可观察状态。不同平台共用一份 SwiftUI 实现，平台适配器通过构建目标选择。ProbeApp 内不使用条件编译。
- 运行 `xcodegen generate --spec Examples/ProbeApp/project.yml`。在 ProbeMac 或 ProbeIOS 方案的环境变量中设置 `PARITY_GALLERY_DEMO=desktop.buttons.default.enabled` 或 `PARITY_GALLERY_DEMO=mobile.buttons.default.enabled`。用 `PARITY_GALLERY_APPEARANCE=light` 或 `dark` 选外观。
- 对照整页网格时清除单个 demo 的变量，设置 `PARITY_GALLERY_PAGE=desktop-buttons-light` 或 `mobile-buttons-light`。在 Xcode 中分别运行两套方案的 `GalleryCaptureTests`，从测试附件导出带页面 ID 的 manifest 与截图。macOS 的模拟激活测试另存，不能代替真实窗口焦点测试。
- 在 SwiftUI 兼容运行时使用 `CROSS_SWIFTUI_APPEARANCE=macOS27` 或 `iOS27` 选择外观。显式设置用于锁定测试条件。Windows 与 Linux 的桌面探针支持 `gallery-list`、`specimen-list`、`gallery <page-id>` 与 `specimen <id> --appearance dark`。图库窗口的尺寸和屏幕缩放独立记录。
- 鸿蒙使用 `ParityDesk` 或 `ParityPhone`。翻页时先核对页面标题和应用所有权。完整截图必须保留上下定位条，取画布内的像素用于比对。缺条、重叠、遮挡、内容截断或画布尺寸异常时先处理采集问题。

## 核对哪些状态已有独立样本

在 `Tools/UIParity` 目录生成标准计划。将同一轮从两套 Apple 参照中导出的图表清单分别放在 `captures/mac` 和 `captures/ios`，再汇总关联关系。

```sh
swift run crossuiparity gallery plan > plan.json
swift run crossuiparity gallery coverage captures/mac/*-manifest.json captures/ios/*-manifest.json > coverage.json
```

先按 `byPlanItem` 搜索源文件和 View，再检查 `sampleIDs`、`missingAppearances` 与 `requiresInteractionVerification`。例如，开关两种外观均有截图，仍需实际切换并核对绑定值。重复输入同一份清单不会增加覆盖数。排除项保留在计划里，统计分母使用 `activePlanItems`。

`summary.uniqueSampleCount` 按小样 ID 去重，`linkedAllAppearancesPlanItems` 统计已具备所需外观的计划项。它们都只表示关联，不能证明目标平台能绘制、响应操作或逐像素通过。保留清单、图表原件、逐格比对和交互证据，按目标平台分别检查。

## 验证交互

先在单个测试应用中核对控件 ID、所属窗口和进程。按下、松开、取消、禁用和重置应分别记录。对静态图表与交互窗口使用不同的输出目录，只有相同角色、焦点和画布尺寸的截图才能进入同一次像素比对。

- iOS 的 [GalleryInteractionTests](Examples/ProbeApp/Tests/iOS/GalleryInteractionTests.swift) 使用 XCUITest 独立启动单例，核对启用按钮、禁用按钮、开关、步进器和文本输入。每项保存操作前、操作后与重置后的截图。通过 Xcode 测试方案 `ProbeIOS` 运行，导出测试结果中的原始附件。
- Windows 与 Linux 的 `DesktopShapeProbe specimen` 默认只采集单个 152 × 84 pt 控件。设置 `PARITY_INTERACTION_SECONDS` 为 1 到 90 之间的整数，可在单次执行中挂载 440 × 560 pt 交互窗口。该参数只控制运行时长，输入由使用者或独立测试驱动提供。程序把版本、进程、标识符、事件类型和状态写成独立 JSON 行，同时写入测量前后的窗口截图。复测时保留原始输出，并从标准输出中筛选带 `specimenID` 的 JSON 行。
- 示例在 Linux 测试机的专用输出目录中运行。将 `probe` 指向已构建的可执行文件。使用远端设备时通过 DazzBuild 同步和执行。交互自动化只操作本次启动的测试窗口，Linux 可通过独立 Xvfb 会话与 AT-SPI 校验窗口和控件。

```sh
CROSS_SWIFTUI_APPEARANCE=iOS27 PARITY_INTERACTION_SECONDS=30 \
  "$probe" specimen mobile.buttons.bordered.enabled --appearance light
```

启用按钮点击一次应从 `Activations: 0` 变为 `Activations: 1`，重置后显示 `Activations: 0`。禁用按钮的状态保持 `Disabled`，点击后回调次数为零。检查 `sequence` 连续、进程一致、触发次数和最终值。重置归零的是示例显示的激活次数，整次运行的累计 `callbackCount` 仍保留。

### 用独立预期核对回调

把一次运行中按顺序记录的事件放在 `events.json` 数组中。单独编写 `expectation.json`。例如，点按桌面开关的轨道，然后重置。

```json
{
  "schemaVersion": 1,
  "specimenID": "desktop.toggles.switch.off",
  "appearance": "light",
  "controlKind": "toggle",
  "enabled": true,
  "initialStatus": "Value: Off",
  "initialToggleValue": false,
  "expectedChanges": [{ "status": "Value: On", "toggleValue": true }],
  "resetStatus": "Value: Off",
  "resetToggleValue": false
}
```

```sh
swift run crossuiparity gallery interaction events.json expectation.json > check.json
```

退出码 0 表示本次记录符合预期，1 表示事件与预期存在差异，2 表示输入有误。对照 `mismatches` 检查事件序号、进程、控件标识、回调计数和状态变化。

点击开关标签和点击轨道要分开测。针对已启用控件，只有明确预期操作不会改变状态时，才同时设置 `"expectsNoChange": true` 和 `"expectedChanges": []`。禁用控件应声明 `"enabled": false` 和空的 `expectedChanges`。两种情形都要保留初始和重置事件，并核对重置后的值。不要用采集到的状态反向生成预期。对安全字段只记录是否为空等非敏感状态。

记录只能证明应用报告的事件序列。还需验证操作实际命中目标控件并核对界面读数，才能判断一次交互是否成功。

### 批量验收多条独立预期

将多条 `GalleryInteractionExpectation` 放入非空 JSON 数组 `expectations.json`，把对应记录按 `<specimenID>-<appearance>-events.json` 放入 `eventsDir` 后一次验收并追踪缺项：

```sh
swift run crossuiparity gallery interactions expectations.json eventsDir > interactions.json
```

- 按 `(specimenID, appearance)` 稳定排序输出机器可读 JSON，含汇总计数与每项 `specimenID`、`appearance`、`controlKind`、`eventsFile`、预期/实际条数、`status`/`passed` 及 `issueCodes`；`eventsDir` 中的无关普通文件不计入分母。
- 拒绝空清单、重复 `(specimenID, appearance)`、非法 ID 路径、路径穿越与输入/子项符号链接，不跟随外部文件。
- 退出码 `0` 表示全部通过，`1` 表示任一项缺失、验证失败或事件文件错误，`2` 表示清单或路径不合法。结果仅代表单例事件序列匹配，不自动代表整页行为、像素或计划通过。

### 按平台核对交互覆盖

基于前面生成的 `coverage.json` 和 `interactions.json`，按目标平台汇总需要交互验证的活跃计划项并输出 `byView`、`byPlanItem` 与分类诊断。

```sh
swift run crossuiparity gallery interaction-coverage coverage.json Linux interactions.json > interaction-coverage.json
```

- 目标名只接受 `Windows`、`Linux`、`"HarmonyOS PC"` 与 `HarmonyOS`（带空格时加引号）。`Linux` 同时核对桌面与移动两端计划项，其余目标只核对所属端。`interactions.json` 不记录运行时宿主机平台，目标平台由调用者声明并写入 `targetPlatformNote`。
- 按 `(specimenID, appearance)` 精确关联。外观不在计划要求内或未在 `coverage.json` 关联时记入 `appearanceMismatchDiagnostics`，目标平台不符记入 `platformMismatchDiagnostics`，失败或出错记入 `failedDiagnostics`。
- 缺少关联样本、外观未关联、缺少批次结果或缺少事件文件均记入 `missingDiagnostics`。未知样本、未关联计划、仅排除项或仅静态计划项归入 `unboundDiagnostics`，静态小样不计入行为覆盖。
- 退出码 `0` 表示输入合法并产出报告（即使覆盖不全或含缺失、失败项），退出码 `2` 表示参数、目标名、结构或重复键有误。报告不自动断言计划、像素或整页行为已通过，对应标志恒为 `false`。

## 校准鸿蒙画布

在 ParityDesk 或 ParityPhone 中用 Prev 和 Next 定位页面，检查页面 ID 后点 Cases，按样本 ID 进入独立小样。记录初始值、操作后的值、重置后的值和底部的 CB 序号。每一步都核对当前应用的前台窗口、控件标识与回调计数。点 Chart 回到同一页的测量画布。不要在 Cases 列表或独立小样上运行画布提取命令。

```sh
swift run crossuiparity gallery locate screen.png
swift run crossuiparity gallery extract screen.png chart.png
swift run crossuiparity gallery compare reference-manifest.json reference.png chart.png
```

使用两条独立定位线提取 304 × 672 pt 的画布。定位信息包含原图坐标和实测比例。保留完整截图并确认页面 ID、应用归属和帧稳定性，再使用原始像素裁切图。屏幕倍率为小数时，横纵轴像素尺寸应能由同一个比例四舍五入得到。报告附上比例可取区间与单元格边界取整误差。这里只解释画布分格时的离散像素，逐通道差异仍按零容差计算。

## 批量检查两端采集目录

每个目录按页放入同前缀的 `<id>-manifest.json` 和三张 `<id>-screen-0.png`、`<id>-screen-1.png`、`<id>-screen-2.png`。一次只比较同一套用例和窗口条件。将单页报告写入两个输入目录之外的新目录，将标准输出保存为汇总。

```sh
swift run crossuiparity gallery batch mac-inactive linux-desktop reports/desktop > desktop.json
```

按清单的页面 ID 对齐。先看缺页、重复页、三帧稳定性和 `windowActivity`，再检查 `summary` 与各页的 `comparison.reportFile`。窗口有效激活状态不同或缺失时保留比较数据，但不能据此判定通过。相同比例下，`totalChangedPixels` 统计整张画布，`sumCellChangedPixels` 只累计参与比较的单元格。两者的差额见 `outsideComparedCellsChangedPixels`，可用于排查内容超出分格的情况。没有可比较的像素时，`hasComparablePixels` 为 false，差异像素数留空。

退出码 0 表示全部通过，1 表示报告存在差异或尚未验证的项目，2 表示命令或输入错误。批量检查不验证交互行为，回调仍需逐项核对。

## 导出跨平台覆盖矩阵 CSV

批量检查完成后，可按参考清单、汇总 JSON 与显式报告目录导出 RFC 4180 UTF-8 CSV 覆盖表，便于在 Windows、Linux 与鸿蒙之间使用同一套测量口径汇总每个参考页面、用例与外观的结果。

```sh
swift run crossuiparity gallery matrix mac-inactive desktop.json reports/desktop > desktop-matrix.csv
```

- 第三个位置参数 `<reportDir>` 显式指定逐页 `*-comparison.json` 所在目录，不读取 `batch.json` 中记录的旧路径，支持将参考目录、汇总文件与报告目录整体移机后复现读取。
- 工具仅接受 `<reportDir>` 当前目录下的普通 `reportFile` 文件名，拒绝路径穿越与输入目录及子文件的符号链接；并逐页交叉校验 `pageID`、模板、逻辑平台、`appearance`、背景主题、单元格顺序、坐标、元数据及汇总数字，发现错配、重复或冲突证据时直接返回退出码 2，不静默覆盖。
- 矩阵保留逻辑 `platform`、`appearance`、`plan_ids`、相对来源文件名（`source_manifest`、`comparison_report`）、页面/行状态、窗口活动性、比例、几何边界差、代表色及像素指标；跨倍率或未运行像素比对时，`changed_pixels`、`max_pixel_channel_delta`、`mean_pixel_channel_delta` 留空且 `exact_passed` 为 `false`。
- 缺页、采集错误、重复、空白格、越格像素、跨倍率与窗口活动性不符均输出明细行且不冒充通过；`behavior_verified` 恒为 `false`，矩阵不代表交互行为验证。文本字段按 RFC 4180 转义并中和电子表格公式前缀。退出码 0 表示成功导出 CSV（需检查 `exact_passed` 列判断逐项结果），退出码 2 表示输入、安全或报告错配错误。

## 从原图测量

在 `Tools/UIParity` 运行以下命令，示例文件名表示从测试附件导出的原图和对应的页面清单。

```sh
swift test
swift run crossuiparity gallery measure desktop-buttons-light-manifest.json reference.png
swift run crossuiparity gallery compare desktop-buttons-light-manifest.json reference.png target.png
swift run crossuiparity pixels reference.png target.png
```

比较前核对两端清单的页面、外观、格子顺序、状态、控件配置与逻辑坐标。比较命令接受一份共同的清单，调用方需先检查目标端清单。每张 304 × 672 pt 的画布分为 2 列、8 行，每格 152 × 84 pt。将三帧相同作为静态画布的稳定性检查。动画单独记录时间、触发条件与关键帧。

邻格阴影可能让前景边界跨到格子边缘。例如白底上灰度为 254 的像素也会进入默认前景。遇到大幅中心偏移时，对照以下两项，再检查原图。

- `foreground.contrastBoundsPtInCell` 只统计前景中相对声明背景的最大 RGB 通道差大于 `backgroundDeltaThreshold`（默认 4）的像素。没有这样的像素时省略该字段。
- `geometryComparison.contrastCenterDeltaPt` 给出两端上述边界中心的差值，单位为 pt，方向为目标减参考。任一端缺少边界时省略该字段。原始边界、裁切检查、严格像素差和通过条件均保持不变。

| 层次 | 应保留的证据 | 如何判定 |
| --- | --- | --- |
| 采集 | 源码版本、环境、设备类型、主题、窗口焦点、比例、原始 PNG 与清单 | 条件不匹配、页面不对或遮挡都需重采。编译成功只能证明能构建 |
| 布局与颜色 | 前景边界、中心偏移、有效覆盖面积、代表色和最大对比色 | 同时报告 pt 与 px。阴影、文字和背景可能影响边界，遇到空白或触边要人工复核 |
| 像素 | 同尺寸原图的差异像素数、最大通道差和平均通道差 | 逐通道零容差。尺寸不同跳过像素判定，保留几何和颜色结果。缩放预览不作证据 |
| 交互 | 输入前后截图、选中值或模型变化、焦点、禁用态和回调次数 | 激活、取消、键盘、拖动、无障碍分别验证。未执行的状态明确标为未测 |
| 回归 | 小样、对应 Gallery 页面和同一运行时影响的其它控件 | 不因总差异减少而自动通过。检查是否新增截断、错位、失效操作或主题回退 |

平台例外需要最小复现、平台及版本、两端原图、残余影响、尝试过的修复和再次复查条件。不同字库、抗锯齿或窗口装饰只是待验证的原因。首轮没有预先豁免这些差异。

### 定位常见色差

排查主题色、背景色或半透明混合偏差时，可对同尺寸的 `reference.png` 与 `target.png` 生成逐像素差异直方图与高频色对。

```sh
swift run crossuiparity pixels histogram reference.png target.png
```

- 与 `pixels` 相同，在预乘 8 位 sRGB 空间按逐通道零容差比较原图，不缩放、对齐或模糊，`summary` 与 `pixels` 一致。
- `maxChannelDeltaCounts` 包含索引 0 到 255 共 256 档，记录每像素四个通道最大绝对差值的分布，第 0 档统计无差异像素数。
- `colorPairs` 按 `reference` 到 `actual` 的方向区分，列出最多 8 组最高频的预乘 sRGB RGBA 变化色对，按计数降序且同计数按 RGBA 升序排列。
- 去重变化色对默认上限 `uniqueColorPairLimit` 为 65536。超过上限时 `colorPairsTruncated` 置为 `true` 并清空 `colorPairs`，`summary` 与直方图仍完整保留。
- 退出码 `0` 表示逐像素完全一致，退出码 `1` 表示存在像素差异，退出码 `2` 表示参数有误、读图失败或两图尺寸不一致。
