# CrossUIBridge

[SwiftCompose](swiftcompose.md) 与 [SwiftArkUI](swiftarkui.md) 共享基于 `CrossUICore` 的递归 `View`、`ViewBuilder`、`State` 与 `Binding`，以及确定性节点身份、组件状态挂载、差分、会话、异步刷新合并、受控值和事件编码。两个框架在编译期绑定各自的元素类型、修饰符和协议指纹。每个根拥有独立会话，多根节点与同父级重复键会被显式诊断。SwiftUI 使用自己的 [宿主协议](host-protocol.md)。

## 生成与检查

修改 `Tools/UICodegen/{compose,arkui}/manifest.json`、对应声明快照或生成模板，然后在仓库根目录执行以下命令。每个框架生成四个 Swift 文件和一个宿主分发器。组件名参与指纹计算，改名后必须同时更新两端。

```sh
node Tools/UICodegen/generate.mjs
node Tools/UICodegen/generate.mjs --check
node --test Tools/UICodegen/tests/*.test.mjs
swift test --filter 'CrossUIBridgeTests|SwiftComposeTests|SwiftArkUITests|NativeGalleryTests|CrossXcodeBuildTests'
```

[覆盖检查](../Tools/UICodegen/tests/coverage.test.mjs) 以仓库内的声明快照和清单为边界，逐项核对 Swift 发射代码与宿主分支。矢量图标的 Swift 绑定在各框架的 Runtime 目录。

| 框架 | 组件 | 有序修饰符 | 属性 ID | 插槽 ID |
| --- | ---: | ---: | ---: | ---: |
| SwiftCompose | 42 | 13 | 118 | 12 |
| SwiftArkUI | 42 | 12 | 121 | 6 |

两个框架的 `ActionMenu` 在宿主内管理展开状态，选择时通过 `onSelect` 返回从零开始的索引。`contextual` 开启长按菜单。`InfoPopover` 在触发控件旁显示说明。`WebLink` 仅接受 HTTPS 链接，默认交给系统打开，设置 `share: true` 后调起系统分享面板，用户自行选择接收方。

SwiftCompose 的 `LazyColumn` 和 SwiftArkUI 的 `List` 可传入非空 `scrollKey`。使用会话内唯一且稳定的页面标识，宿主会在页面重建时恢复位置，会话重置时清除记录。Compose 的列表作为 Scaffold 唯一内容时还会还原大标题折叠位置。

两端 `DatePicker` 默认内嵌。传入非空 `dialogLabel` 时显示同名按钮，点击使用系统日期对话框。选择新日期并确认后才触发 `onDateSelected`，取消或关闭保留原值。日期仍按 UTC 零点秒数传递。

计数按框架内去重的 ID 统计。静态检查验证映射存在，不能推断整个上游 SDK 的覆盖率或全部交互行为。[原生 Gallery 测试](../Tests/NativeGalleryTests/CatalogTests.swift) 使用真实入口和无界面宿主，经过 JSON 批次回放，检查输入、清空、列表详情、点击、返回和会话重建。视觉、输入法与平台生命周期仍需用 CrossXcodeBuild 构建后在设备上复核。

## 1. `SwiftCompose` 与 `SwiftArkUI`：白名单驱动的双端成对生成器契约

### 1.1 上游声明源

两个框架分别以固定版本锚定的官方机器可读声明作为唯一上游输入源：

| 框架 | 上游声明源 | 提取内容 |
| --- | --- | --- |
| `SwiftCompose` | 固定版本锚定的 Jetpack Compose / Material 3 公开 API 声明元数据 | `@Composable` 组件与重载签名、参数类型与默认值、枚举与密封配置类型、`Modifier` 链式扩展 |
| `SwiftArkUI` | 固定版本锚定的 HarmonyOS SDK ArkUI 公开 `.d.ts` 声明文件 | 组件构造签名、链式属性方法、事件回调负载类型、系统枚举与结构化选项接口 |

上游声明源的版本标识与内容哈希必须锁入清单元数据；解析器仅消费稳定公开声明，自动排除内部注解、实验标记与已废弃符号。

### 1.2 清单驱动的精选白名单（Manifest-Driven Curated Allowlist）

生成器采用**显式白名单准入**而非盲目 100% 全量转储：

- **为何必须精选白名单**：
  1. 上游工具包包含大量依赖平台本地同步闭包或原生上下文对象的原语（如自定义测量协程、帧内绘制回调、原生 Activity/UIAbility 句柄），无法在不破坏帧预算与线程安全的前提下跨语言往返；
  2. 盲目全量生成会放大上游次版本波动面、产出大量不可用或冲突重载、拖慢 Swift 编译，并容易在 ArkTS 侧触发严格静态类型违规；
  3. 显式白名单保证每一个对外暴露的组件、属性、修饰符与事件都具有确定、紧凑且可验证的跨边界编码与宿主展开语义。
- **清单条目契约**：每条白名单条目必须显式声明：
  1. 上游权威符号与精确重载消歧键；
  2. Swift 侧公开名称、参数标签与默认值策略；
  3. 参数、有序修饰符与具名插槽到跨边界编码的映射规则（标量、强类型枚举、结构化值对象、颜色/尺寸/边距、保序修饰操作、具名插槽键、事件句柄、受控绑定或控制器句柄）；
  4. 最低系统 API 等级与不满足版本时的编译期标注或显式降级行为；
  5. 需接入 §1.4 手写边界时的显式覆盖声明（`manual override`）。
- **未列默认拒绝与漂移即失败**：未列入白名单的上游符号一律不生成；若白名单条目引用的上游符号已删除、改名或参数类型不兼容，生成器必须**立即报错退出**，严禁静默跳过或退化为弱类型透传。

### 1.3 双端成对代码生成产物与模式指纹校验

生成器在单次确定性执行中，从同一份「上游声明源 + 白名单清单」成对输出三组严格同步的产物：

1. **强类型 Swift 声明式 DSL（`SwiftCompose` / `SwiftArkUI`）**：
   - 生成不可变值语义的组件类型、保序修饰符链、具名插槽构造器、系统枚举与配置结构体，确保非法修饰符组合与类型错误在 Swift 编译期即被拦截；
   - 组件树在运行时编码为确定性分配的紧凑整型编号与强类型载荷（禁止以松散字符串表达式或动态脚本拼接传输界面描述），并严格区分三类结构：
     - **组件与属性**：以 `(kindId, propId, typedPayload)` 表达节点种类与具名标量/结构化属性；
     - **保序修饰符链**：编码为**有序修饰操作列表** `[(modifierId, typedPayload)]`，完整保留链式顺序并允许同类修饰符重复出现（例如 `.padding().background().padding()`），严禁压平为无序属性映射或位掩码；
     - **具名插槽**：编码为**带显式插槽键的子树绑定** `[(slotId, childSubtree)]`（覆盖如 `Scaffold` 顶栏/底栏/悬浮按钮、`Navigation` 标题/菜单、`Tabs` 标签栏等多插槽组件），使同一组件不同插槽间的 `nodeId` 派生与增量差分相互隔离。
2. **零启发式宿主分发器（Host Dispatcher）**：
   - **Android Kotlin Compose 分发器**：按生成的穷举分支（exhaustive `when`）将每个 `kindId`、`propId`、`modifierId` 与 `slotId` 直接映射至对应 Jetpack Compose `@Composable`、保序 `Modifier` 链与具名插槽 lambda；严禁内置风格猜测、控件降级替换或回退至 SwiftUI 启发式逻辑。
   - **HarmonyOS 严格 ArkTS 分发器**：完全满足 ArkTS 严格静态类型与**名义类型（Nominal Typing）**规范——为全部解码节点、修饰操作、插槽绑定与事件载荷生成具名类或接口，**零 `any`、零 `unknown` 隐式透传、零索引签名与无类型属性袋、零结构化字面量匿名类型逃逸、零运行时动态属性名索引与零反射/`Object.keys` 展开**；按生成的穷举 `switch` 与强类型解码函数直接调用对应 ArkUI 原生组件、有序链式属性与具名插槽构造器。
3. **确定性编号、协议模式指纹（Schema Fingerprint）与双端中止握手**：
   - 生成器先对规范化后的白名单条目按规范字典序（或清单显式固定编号）确定性分配全部 `kindId`、`propId`、`modifierId`、`slotId` 与枚举鉴别值，再对完整规范化模式计算确定性指纹 `(toolkitId, schemaVersion, schemaHash)`，同步写入 Swift 侧与宿主侧生成产物。
   - 宿主会话建立（含进程启动与宿主重建重连）时，双端必须交换并比对 `(toolkitId, schemaVersion, schemaHash)`。一旦失配（例如 Swift 产物与宿主分发器版本不一致），**双端必须同步中止会话**：宿主立即拒绝挂载与应用任何增量批次并回报携带双方版本号与指纹的结构化失配错误；Swift 运行时同步将该会话标记为已终止、停止继续冲刷后续批次，并以 `schemaMismatch` 错误立即取消所有挂起控制器命令，严禁按错位编号静默解释节点。

### 1.4 手写边界（Hand-Written Boundaries）

白名单代码生成专注数据驱动的声明式组件与修饰符；以下两类有状态或跨平台同构能力明确归口手写契约，并在白名单中以稳定强类型句柄引用：

1. **命令式与异步控制器（Imperative & Async Controllers）**：
   - 涵盖导航栈控制器（压栈、弹栈、替换与路径双向同步）、模态呈现控制器（底部表单、对话框、警告框与异步关闭完成信号）、焦点控制器（请求/清除焦点与焦点移动）、滚动控制器（按索引或偏移滚动与可见区间读取），以及提示条（Snackbar / Toast）队列控制器。
   - **生命周期、队列溢出、因果顺序与重建恢复契约**：
     - 每个控制器由 Swift 侧分配唯一不可变 `controllerId`，绑定于所属根渲染器会话；
     - **因果提交顺序**：同一交互事件或求值轮次内发出的控制器命令，必须在当轮 `delta` / `full` 树批次提交宿主完成**之后**按 `commandSeq` 单调序执行（例如先向列表追加新项再调用 `scrollTo` 定位新尾项，宿主必然先看见新挂载项再执行滚动）；
     - **挂载前有界队列与溢出策略**：目标节点尚未挂载时，控制器维护有界待发队列并在首次挂载后按序冲刷；达到容量上限时，幂等目标态命令（如 `scrollTo`、`requestFocus`）按同类合并覆写为最新目标，非幂等序列化命令（如提示条入队、导航命令）按控制器策略淘汰最旧条目或拒绝新入队条目，并立即以显式 `cancelled` / `queueOverflow` 错误终结被丢弃命令的调用方，严禁静默挂死；
     - **宿主重建（`sessionEpoch` 递增）恢复**：当宿主页面因系统配置变更或内存回收重建而 Swift 视图树仍存活时，旧 `sessionEpoch` 下全部飞行中异步命令必须立即以 `cancelled` / `interrupted` 终结（不得遗留永久等待者）；新 `sessionEpoch` 执行 `full` 全量重同步时，宿主按既有 `controllerId` 重建原生控制器实例并恢复 Swift 侧声明式持有的状态（如导航栈条目与呈现状态）；
     - **卸载与销毁回收**：目标节点卸载、视图树切换或根宿主销毁时，所有未完成异步命令立即以 `cancelled` 终结并清空队列，同时向宿主发送显式 `disposeController(controllerId)` 回收原生状态对象，严禁残留回调误触发后续重建的同位置控件或造成宿主侧泄漏。
2. **平台无关自定义图形与矢量逃生舱（Custom Graphics & Vector Escape Hatch）**：
   - 为支持上层跨平台组件库与应用在原生控件容器内嵌入平台无关的矢量图标、标识或轻量自定义图形，`SwiftCompose` 与 `SwiftArkUI` 共同提供受控的同构矢量叶子节点（双端手写实现）：
     - 接收确定性矢量指令集（路径指令 Move / Line / Quad / Cubic / Arc / Close、奇偶与非零填充规则、描边宽度/端点/连接样式、颜色载荷支持纯色、线性/径向渐变以及语义前景色占位符 `currentContentColor`、逻辑 `viewBox`、缩放适配模式与可选的方向性水平镜像标记 `autoMirrorInRTL`）；
     - 分别由原生 Compose 绘制原语与原生 ArkUI 路径/画布原语直接渲染：绘制期将 `currentContentColor` 解析为当前原生主题/容器继承前景色（Compose `LocalContentColor` / ArkUI 继承前景色），并在 RTL 布局且 `autoMirrorInRTL = true` 时自动水平镜像；自然参与外层原生容器的尺寸约束、点击热区与无障碍标注；
     - **叶子边界禁令**：逃生舱严格限定为无子节点的绘制叶子，禁止在其内部反向嵌套声明式子视图，亦禁止利用逃生舱重新自绘原生按钮、开关、输入框或滚动列表。

## 2. 状态、事件与系统边界契约

### 2.1 Swift 拥有单一响应式状态源

- **原始元素闭包与自定义 `View` 状态边界**：直接组合原生元素（`ComposeElement` / `ArkUIElement`）时，若在根渲染闭包外捕获普通 Swift 变量（如 `var count = 0`），其生命周期、实例隔离与并发安全由调用方自行维护；需要组件级状态隔离、卸载清理或异步刷新的界面应使用自定义 `View` 与 `@State` / `@Binding`，由所属 `BridgeSession` 的 `NativeStateStore` 统一托管。
- **组件挂载生命周期与代次隔离**：组件 `@State` 按 `(所属会话根, 逻辑组件路径, 视图类型, 属性位置)` 存储并分配单调递增的挂载代次（`generation`），其中逻辑组件路径涵盖父组件、具名插槽、条件分支、显式 key 与同级位置，与线上 `nodeId` 解耦；路径节点查找与任意线程析构互斥同步，并按对象身份校验移除，避免旧路径析构误删同段新建路径。写入已挂载 `@State` 不会污染未挂载初值；卸载槽位在最后一轮渲染成功提交后裁剪，旧代次的 `Binding` 写入成为安全空操作并保留卸载前快照，旧事件令牌同步失效，重新挂载到同一路径时从原始初值开始。
- **作用域隔离与跨线程写入边界**：
  - `body` 求值以及通过 `registerHandler` / `registerModifierHandler` 注册的原生组件与修饰符事件处理器，均在线程本地、栈式隔离的挂载作用域中运行；即使把同一个含 `@State` 的 Swift 结构体值跨根复用、在同一父视图中多次作为兄弟复用或卸载重挂，渲染与原生事件也严格隔离到各自挂载槽位，不会发生后挂载者覆盖已有事件闭包的冲突。
  - 在 `body` 或已注册事件处理器内获取的 `$state`（`Binding`）直接绑定对应 `(会话存储, 槽位, 挂载代次)`，可在任意线程安全读写；单一挂载（未跨根、未多兄弟复用、未跨代次重挂）的视图所保存的裸闭包亦可跨线程读写该槽位。
  - **复用同一含 `@State` 视图值时的裸逃逸回调边界**：若将同一个含 `@State` 的结构体值复用于多个根、多个兄弟位或卸载重挂，在 `body` 内直接捕获 `self` 并逃逸到渲染与原生事件作用域之外执行的裸闭包（既未注册为原生事件处理器，也未显式捕获 `$state`），因各挂载实例共享同一底层存储句柄，作用域外无法区分归属；运行时会将其安全降级为无副作用空操作，避免污染初始值或误改其它挂载。涉及异步回写、保存外部回调或跨视图传递状态时，应显式捕获 `$state`（`Binding`）；常规界面交互回调应通过原生组件或修饰符事件正常注册。
- **合批求值与异步刷新**：状态变更的树求值与批次提交仅在所属根会话的串行执行上下文中完成，遵循 [performance.md](performance.md) §2 的重入求值收敛上限（单次提交最多合批 **8** 轮合法重入更新即强制停止），按 [performance.md](performance.md) §6.2 产出 `noop / delta / full` 三态批次（并在节点数 `≥ 8` 且变更率 `≥ 70%` 时自动回退 `full`）。同步宿主事件走事件后立即渲染路径（`dispatchEventAndRender`），不触发冗余异步刷新；外部或后台线程对 `@State` / `@Binding` 的写入线程安全地更新槽位，并合并为单次宿主刷新回调（通过 `setRefreshHandler` 通知宿主在其主线程消费 `renderIfNeeded`——Android 经 JNI `Runnable` 派发主线程 `nativeRenderIfNeeded`，HarmonyOS 经 N-API `napi_threadsafe_function` 派发 JS 主线程 `swift_arkui_render_if_needed`），禁止后台线程绕过会话批次顺序直接驱动宿主视图。
- **批次应用事务原子性**：宿主应用任意 `delta` 或 `full` 批次必须满足原子提交语义；若解码失败或状态不一致，宿主严禁遗留半更新节点树，须回滚或失效本地基线，对可恢复的代次/基线失步请求 `full` 全量重同步，对不可恢复的编解码/模式故障中止会话并上报结构化致命错误。

宿主销毁时调用 `close()`，清除模型闭包、处理器、挂载状态与挂起刷新，终止钩子只运行一次。同一会话的宿主重连通过 `beginNewSessionEpoch()` 递增代次并清空旧基线与旧事件令牌，但保留已挂载 `@State`；宿主拒绝旧代次的完整快照。新挂载创建独立会话。仅含确认的增量批次沿用原树，Kotlin 和 ArkTS 宿主只复制通往变更节点的分支及对应插槽。

### 2.2 受控值回写、输入法卫生与呈现态竞态消解

针对同时受 Swift 状态控制与用户高频原生交互驱动的组件，双端必须遵守以下闭环契约：

1. **受控值回写与回声环路防护（Controlled Value Write-Back）**：
   - 适用于文本输入、开关、滑块（含多值区间滑块）、单/多选、分页索引等受控组件。
   - 本地编辑序号 `localEditSeq` 与确认序号 `ackEditSeq` 严格按三元组 **`(sessionEpoch, nodeId, propId)`** 独立维护，既避免多受控属性控件（如区间滑块的起止值）相互误杀确认序号，又避免宿主重建（`sessionEpoch` 递增）后旧代次序号污染新会话。
   - 用户在原生控件触发输入时，宿主递增对应 `(sessionEpoch, nodeId, propId)` 的 `localEditSeq` 并上报 `(sessionEpoch, nodeId, propId, eventKind, newValue, localEditSeq, isComposing)`。
   - Swift 侧处理事件后下发属性更新时附带 `ackEditSeq` 与单调递增的强覆写状态修订号 `stateRev`；宿主按同一 `(sessionEpoch, nodeId, propId)` 记录已应用的 `lastAppliedOverrideRev`：
     - Swift 拒绝重复和倒序的非零编辑序号。当 `ackEditSeq < currentLocalEditSeq` 时，即使是格式化覆写，宿主**忽略该过期回写**，防止覆盖用户持续键入的字符或导致光标回弹；
     - 当 Swift 侧因业务格式化、截断、校验或显式清空主动改写值时，递增 `stateRev` 并下发 `forceOverride = true`；宿主**仅在 `ackEditSeq >= currentLocalEditSeq` 且 `stateRev > lastAppliedOverrideRev` 时**执行强制同步并更新 `lastAppliedOverrideRev = stateRev`，防止 `≥ 70%` 触发的 `full` 全量快照重同步或无关兄弟变更重复重放历史强覆写而抹掉用户新输入；
   - 宿主在响应 Swift 下发批次编程式写入原生控件值时，必须抑制自身的 `onChange` 反向事件上报，从根源阻断 `Swift → Host → onChange → Swift` 回声死循环。
2. **输入法组合态保护（IME Composition Hygiene）**：
   - 文本变更上行事件必须携带 `isComposing` 标记，指示原生编辑器当前是否处于未上屏组合输入态（composing region active）。
   - 当 `isComposing == true` 时：宿主不得以普通回声同步打断组合态或重置选区光标，Swift 侧的常规输入校验与格式化亦不得下发 `forceOverride = true`；仅显式外部重置（如用户点击清空按钮、表单重置）或控件卸载允许安全终止组合态并应用新值。
   - 组合结束后的单段格式化按 UTF-16 偏移分别映射选区两端。保留相同前缀中的偏移与相同后缀中的相对位置，插入点落到新内容之后。替换区内部的偏移截到替换区末尾，避免切开代理对。仅移动光标不产生文本变更。ArkUI 延迟设置选区前要检查焦点、页面活跃状态和编辑代次。
3. **模态层与导航栈并发竞态消解（Dismiss & Navigation Race Guard）**：
   - **模态层（Sheet / Dialog / Alert）**：
     - 每次模态呈现绑定唯一不可复用的 `presentationToken`，并支持声明式 `isDismissable`（或关闭拦截请求）控制是否允许用户手势/外部点击直接关闭；
     - **交互中途取消静默**：用户拖动底部表单或侧滑但中途松手恢复原位时，宿主严禁发射 `didDismiss`；
     - 仅在手势、遮罩点击或系统返回键确认关闭时，宿主上报 `didDismiss(sessionEpoch, presentationToken)`；若 Swift 侧已关闭旧呈现并打开新呈现（令牌已变），运行时直接丢弃过期 `didDismiss`，绝不误关新模态层；
     - 若 Swift 侧主动将呈现态置为关闭，宿主执行关闭后回传对应令牌的完成确认，且同一 `presentationToken` 的业务关闭回调至多触发一次。
   - **导航栈（Navigation Stack）**：
     - 每个导航栈维护单调递增的 `stackSeq`，每个压栈目标项绑定唯一不可复用的 `entryId`；
     - 用户侧滑返回中途取消时严禁发射 `didPop`；确认完成单级或多级退栈时，宿主上报 `didPop(sessionEpoch, controllerId, baseStackSeq, poppedEntryIds)`；
     - 若 Swift 侧并发执行了 `push` / `replace` 使 `currentStackSeq > baseStackSeq`，运行时按 `entryId` 集合确定性收敛：丢弃指向已被替换条目的过期退栈，仅移除仍存在于当前栈中的 `poppedEntryIds`（若有），并递增 `stackSeq` 下发权威栈差量使宿主与 Swift 栈序完全一致，杜绝误弹新压入页面或双端栈错位。

### 2.3 稳定节点身份、增量差分与防过期事件

1. **稳定身份**：结构化视图路径与显式数据键共同决定节点 `nodeId`（对齐 [performance.md](performance.md) §3.1）；原生虚拟列表（Compose `LazyColumn` / `LazyRow`、ArkUI `LazyForEach` / `ForEach`）的每一项必须绑定稳定且唯一的业务键，严禁以易变位置下标充当跨帧复用身份。
2. **宿主不可变引用缓存与会话代次恢复**：
   - 宿主应用 `delta` 批次时仅替换变更节点的不可变快照与变更容器子序，未变节点保持原对象引用，使原生框架以 `O(1)` 引用比较跳过未变子树重组；
   - 当宿主因系统配置变更、页面重建或后台回收丢失内存节点树时，必须递增 `sessionEpoch` 并请求 `full` 全量快照重同步；接收端检测到基线缺失或 `sessionEpoch` 不匹配时，严禁在空树/旧树上应用 `delta` 或接受 `noop`（对齐 [performance.md](performance.md) §6.2）。
3. **飞行中事件防过期（Anti-Stale Event Guard）**：
   - 宿主发往 Swift 的所有交互事件必须携带 `(sessionEpoch, nodeId, handlerToken)`。
   - 若到达 Swift 侧时会话代次已过期、节点已卸载或事件句柄令牌已替换，运行时必须立即丢弃该事件，严禁触发已销毁子树闭包或操作已释放控制器。

### 2.4 移动系统边界不变量

SwiftUI 与原生框架在移动端均须满足以下统一的操作系统边界契约：

1. **边到边（Edge-to-Edge）与动态安全区**：窗口默认启用边到边绘制，状态栏、手势导航条、屏幕挖孔/折痕及软键盘（IME）动态遮挡区域均作为结构化边距实时上报并驱动内容避让，禁止写死固定像素高度。
2. **系统栏前景亮度同步**：状态栏与导航栏图标的前景深浅模式必须随当前页面有效明暗主题或显式栏样式实时同步，保证高对比可读性，页面切换或深浅色切换后不得残留旧亮度状态。
3. **IME 避让单源性**：同一视图层级仅允许单一机制处理软键盘避让（SwiftUI 由安全区环境统一避让；原生框架由原生 Insets / 避让修饰符统一处理），严禁宿主窗口自动缩放与内容内边距避让叠加导致双倍留白。
4. **系统返回手势仲裁链**：系统返回手势严格按以下顺序逐级仲裁：
   - 活跃文本选区或软键盘收起；
   - 顶层模态层（Menu / Dialog / Alert / Sheet）关闭；
   - 当前导航栈退栈或页面显式注册的返回拦截器；
   - 交还操作系统默认返回/退出行为。
   任何处于根页且无活跃模态或拦截器的状态必须放行系统返回，严禁无条件吞没。
5. **无障碍与系统环境联动**：各框架均实时响应系统深浅色切换与系统字体缩放变更；SwiftUI 完整桥接语义树到系统读屏，原生框架保留原生控件无障碍行为并透传显式语义覆盖修饰符。

## 3. 自动化验证门禁

以下三类检查适用于两个原生框架。

1. **无头主机类型检查与树快照回归门禁（macOS / Linux）**：
   - 在不依赖移动真机、Android NDK / Gradle 或 HarmonyOS SDK 的 macOS / Linux 主机上，完整编译并静态类型检查 `SwiftCompose` 与 `SwiftArkUI` 模块。
   - 基于确定性无头模拟宿主运行自动化套件，覆盖：
     - 代表性布局、保序修饰符链、具名插槽、列表、表单、导航、模态与矢量逃生舱（含 `currentContentColor` 与 `autoMirrorInRTL`）的树结构快照一致性；
     - 局部状态更新的 `noop / delta / full` 三态批次与 `70%` 回退阈值、重入 8 轮收敛上限、批次应用原子性、节点身份稳定性及会话代次失步全量重同步；
     - 按 `(sessionEpoch, nodeId, propId)` 隔离的 `ackEditSeq` 过期回声丢弃、`stateRev > lastAppliedOverrideRev` 幂等强同步（含 `full` 快照重同步不重复覆写）、`isComposing` 组合态保护与零反向回调环路；
     - 模态层 `presentationToken`（含不可关闭/手势中途取消）与导航栈 `stackSeq`/`poppedEntryIds` 并发 `push`/`pop` 竞态及飞行中过期事件丢弃；
     - 控制器命令的「先树提交、后命令执行」因果顺序、有界队列溢出取消、`sessionEpoch` 递增重建恢复、卸载 `disposeController` 回收，以及模式指纹 `(toolkitId, schemaVersion, schemaHash)` 失配时的双端同步中止。
2. **代码生成确定性与漂移门禁**：
   - 相同上游声明源与白名单输入下，重复执行生成器必须产出字节级完全一致的 Swift DSL、宿主分发器与模式指纹产物。
   - 持续集成执行只读漂移校验：凡修改白名单、上游声明源或生成器逻辑却未同步提交生成产物，或手改已生成文件，门禁立即失败；白名单引用不存在或签名漂移的上游符号时同样立即失败。
3. **双端宿主严格编译门禁**：
   - **Android（Kotlin Compose）**：生成的 Kotlin 分发器与手写控制器/矢量绘制层必须在目标工具链下通过零未穷举分支、零类型警告的严格编译，并运行分发器级节点展开与回写防环路测试。
   - **HarmonyOS（严格 ArkTS）**：生成的 ArkTS 分发器与手写控制器/矢量绘制层必须在目标 HarmonyOS SDK 严格 ArkTS 静态检查与编译下零错误通过，明确拦截 `any`、隐式 `unknown`、索引签名与无类型属性袋、动态属性索引与非名义类型展开。

### 设备与增量更新回归

- Android 的栈顶 Activity 处理重复启动。宿主进入后台时保留会话，暂停交互事件，恢复后继续使用原模型。销毁时释放节点和受控状态。鸿蒙重新挂载后，旧挂载的批次和异步窗口回调失效。
- 系统返回优先由原生弹层处理。普通详情页使用导航栏的返回回调。鸿蒙只查找当前选中的标签页。设备回归命令见 [SwiftComposeGallery](../Examples/SwiftComposeGallery/README.md) 和 [SwiftArkUIGallery](../Examples/SwiftArkUIGallery/README.md)。
- Swift 对未变树和叶节点更新单次遍历生成补丁，结构变动仍按节点身份计数。ArkUI 每次树变动后重建一次节点索引，仅回执批次复用索引。Compose 在一次遍历中定位所有已编辑控件。
- 运行下列基准检查 2,000 行列表的单行更新和相邻空提交。计时包括 Swift 差分、数组写入及增量编码，不含平台布局、绘制或设备通信。以补丁数量和相对字节数作为可重复断言。

```sh
swiftc -O -whole-module-optimization -parse-as-library -package-name CrossSwiftUI -module-name CrossUICore -emit-module -emit-object Sources/CrossUICore/*.swift -emit-module-path .build/CrossUICore.swiftmodule -o .build/CrossUICore.o
swiftc -O -parse-as-library -package-name CrossSwiftUI -I .build .build/CrossUICore.o Sources/CrossUIBridge/*.swift scripts/gallery/NativeBridgeBenchmark.swift -o .build/native-bridge-bench
.build/native-bridge-bench
```

## 4. 未决问题

- 原生框架跨边界增量批次的底层线格式选型（定长二进制帧 vs. 紧凑结构化缓冲）以及高频滚动观察回调的节流阈值，如何与 [performance.md](performance.md) §6.2 保持统一的性能度量口径。
- 多段同时替换或重排字素簇时，业务格式化器如何提供显式选区映射。
- 当上层应用需要在 `SwiftCompose` 或 `SwiftArkUI` 页面中嵌入少量外部第三方原生组件（如地图或视频播放器）时，自定义原生扩展槽位的白名单注册、模式指纹扩展与生命周期桥接如何对外开放。
