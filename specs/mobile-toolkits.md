# 移动端双通道与原生工具包规范

状态：草案 v0.1

本规范定义 CrossSwift 在移动平台（Android 与 HarmonyOS）上的双通道渲染架构，明确 `SwiftUI`（iOS 1:1 复刻通道）与 `SwiftCompose` / `SwiftArkUI`（白名单驱动生成的原生工具包绑定通道）的职责边界、代码生成契约、状态与系统边界不变量以及自动化验证门禁。

四层架构、单一布局权威、共享宿主协议与性能基线见 [architecture.md](architecture.md)、[layout.md](layout.md)、[host-protocol.md](host-protocol.md) 与 [performance.md](performance.md)。

## 1. 目标与非目标

### 目标

- **通道职责正交**：在同一响应式运行基座之上，清晰分离「追求跨端一致 iOS 视觉与交互语义的 `SwiftUI` 通道」与「追求目标平台地道原生体验的 `SwiftCompose` / `SwiftArkUI` 通道」，终止以启发式分支将同一棵 `SwiftUI` 视图树强行变形为 Material 3 或 ArkUI 的做法。
- **零启发式原生保真**：`SwiftCompose` 与 `SwiftArkUI` 以强类型声明式 Swift API 直接描述 Jetpack Compose 与 ArkUI 原生组件树，经成对生成的宿主分发器无损展开为目标原生节点；布局、动效、手势、排版、主题与无障碍完全交由目标原生工具包承担。
- **单源锁定与可验证演化**：通过清单驱动的精选白名单与双端成对代码生成，保证 Swift 声明式 API、跨边界协议模式（Schema）与宿主分发器严格同源，并支持在无移动真机或目标 SDK 的 macOS / Linux 主机上完成无头编译、类型检查与树快照回归测试。
- **支撑多元上层消费者**：同时服务直接面向单端或双端构建原生界面的应用，以及在内部按平台分别面向 `SwiftUI`、`SwiftCompose` 与 `SwiftArkUI` 封装统一接口的上层跨平台组件库。

### 非目标

- 不追求通过 `SwiftUI` 视图树自动翻译或启发式映射产出符合 Android / HarmonyOS 平台设计规范的原生界面。
- 不对上游 Jetpack Compose 或 HarmonyOS ArkUI 的全部公开符号做盲目全量（100%）自动转储，不生成无法安全跨边界表达的同步布局回调、帧内画布回调或平台内部实验接口。
- 不在本规范中定义任何上层跨平台组件库的设计令牌、视觉体系或高阶业务组件 API。
- 不在 `SwiftCompose` 与 `SwiftArkUI` 通道内复写目标原生工具包的布局引擎、手势竞技场或无障碍树；不在本规范中规定具体仓库目录布局或构建脚本编排细节。

## 2. 双通道移动架构与依赖边界

```mermaid
flowchart TB
    Consumer["上层跨平台组件库或应用"]

    subgraph ChA["通道 A：SwiftUI（iOS 1:1 复刻 · 完整四层主干）"]
        SUI["SwiftUI 门面模块（Layer 4 · iOS 语义）"]
        L3["Layer 3 完整控制面（唯一布局引擎 · 手势/焦点仲裁 · 动画插值 · 保留树差量）"]
        L2["移动端 SwiftUI 数据面宿主（Layer 2 · 绝对坐标摆放 · 叶子测量 · iOS 控件绘制）"]
        SUI --> L3 --> L2
    end

    subgraph ChB["通道 B：原生工具包绑定（跳过 Layer 3 布局与手势控制面）"]
        SC["SwiftCompose 模块（生成 DSL + 手写控制器与矢量逃生舱）"]
        SA["SwiftArkUI 模块（生成 DSL + 手写控制器与矢量逃生舱）"]
        BSub["共享运行时基座（响应式状态追踪 · 稳定节点身份 · 三态增量批次 · 会话代次）"]
        CDisp["Android 生成分发器 → 原生 Jetpack Compose（原生布局 · 动效 · 手势 · 排版 · 无障碍）"]
        ADisp["HarmonyOS 生成分发器 → 原生 ArkUI（原生布局 · 动效 · 手势 · 排版 · 无障碍）"]
        SC --> BSub
        SA --> BSub
        BSub --> CDisp
        BSub --> ADisp
    end

    OS["移动操作系统底层能力（IME · 安全区与系统栏亮度 · 系统返回手势 · 无障碍服务 · 剪贴板/URL · 帧时钟）"]

    Consumer --> SUI
    Consumer --> SC
    Consumer --> SA
    L3 -.->|"复用响应式追踪与增量传输基座"| BSub
    L2 --> OS
    CDisp --> OS
    ADisp --> OS
```

### 与四层架构及权威边界的对应关系

| 维度 | 通道 A：`SwiftUI` | 通道 B：`SwiftCompose` / `SwiftArkUI` |
| --- | --- | --- |
| 产品定位 | 在 Android 与 HarmonyOS 上 1:1 复刻 iOS 视觉、几何与交互习惯 | 在 Android 与 HarmonyOS 上直接发射原生 Jetpack Compose / ArkUI 界面 |
| 四层归属 | 完整运行 [architecture.md](architecture.md) 的 Layer 4 → Layer 3 → Layer 2 → OS 渲染主干 | 复用 Layer 3 的响应式状态追踪、稳定节点身份与 [performance.md](performance.md) §6.2 的三态增量批次传输基座；**跳过** Layer 3 布局引擎、手势/焦点仲裁与动画插值，不使用 [host-protocol.md](host-protocol.md) 的 SwiftUI 精简节点集 |
| 布局权威 | **Layer 3 唯一布局引擎**（提案-尺寸协商 + 同源叶子测量 + 绝对坐标摆放，见 [layout.md](layout.md)） | **目标原生工具包**（Jetpack Compose 测量与修饰符链、ArkUI 原生布局容器与约束） |
| 动效与手势 | Layer 3 驱动时间线插值与统一根坐标手势仲裁（原生滚动惯性等明确例外见 [host-protocol.md](host-protocol.md)） | 目标原生工具包原生驱动过渡动效、物理弹簧、按压涟漪与手势竞争 |
| 排版与主题 | 遵循 iOS 排版与 SwiftUI 环境值；文本尺寸经 `LeafMeasurer` 与渲染同源测量 | 目标原生工具包直接承担字体回退、系统动态字号、原生主题令牌与深浅色语义 |
| 无障碍 | Layer 3 维护语义树并映射至系统无障碍服务 | 原生控件天然提供平台无障碍角色、焦点遍历与语义树，并接受显式语义覆盖 |
| 操作系统接入 | 仅在底部接入 IME、无障碍、安全区、系统返回手势、剪贴板/URL 与帧时钟 | 同样遵循统一的系统安全区、系统栏前景亮度、IME、返回手势、无障碍与剪贴板/URL 契约 |

### 模块依赖与隔离不变量

1. **三模块平行无耦合**：`SwiftUI`、`SwiftCompose` 与 `SwiftArkUI` 作为三个并列的声明式顶层模块，彼此之间严禁直接依赖。上层应用或跨平台组件库按目标平台条件选择消费其中一个通道，严禁在同一棵视图树内混插跨通道子节点。
2. **声明式层零平台运行时依赖**：`SwiftCompose` 与 `SwiftArkUI` 的 Swift 声明式 API、节点编码、响应式求值与三态增量差分层不得依赖移动端 JNI、N-API、Android SDK 或 HarmonyOS SDK，确保在 macOS 与 Linux 主机上可完整编译并执行无头测试；跨语言桥接严格收敛在各端宿主适配层。
3. **多根隔离边界**：若同一应用存在在独立页面间分别使用通道 A 与通道 B 的需求，仅允许在「独立根宿主表面」（如独立路由页或独立容器窗口）分别挂载彼此隔离的根渲染器实例，各自维护独立的状态表、生命周期表、控制器表与会话代次（对齐 [performance.md](performance.md) §3.1）。

## 3. `SwiftUI` 通道：iOS 1:1 复刻契约与旧双轨退役规则

### 3.1 iOS 1:1 复刻契约

在 Android 与 HarmonyOS 上，`SwiftUI` 通道以 iOS 视觉、几何与交互习惯作为唯一参照标准（与 [host-protocol.md](host-protocol.md) §5 中桌面端固定单一视觉参照的原则一致）：

- **统一控制面与数据面契约**：所有堆栈、网格、框架约束、背景/覆盖层、列表/表单分组、导航栏、标签栏、弹窗/底部表单/确认对话框均按 SwiftUI 语义由 Layer 3 布局引擎计算精确逻辑几何框，移动端数据面宿主按绝对坐标摆放并渲染 iOS 风格控件与视觉层。为支撑布局权威与一致性门禁，移动端数据面宿主同时提供：
  - **同源叶子测量（`LeafMeasurer`）**：实现与真实渲染同源的 `measureText` / `measureControl`（对齐 [layout.md](layout.md) §3 与 [performance.md](performance.md) §4.1 的跨边界文本度量缓存），确保 Layer 3 几何计算与移动端实际排版尺寸一致；
  - **只读几何调试查询（`queryNodeBounds`）**：按 [host-protocol.md](host-protocol.md) §2.2 返回已挂载节点相对根内容区的实测逻辑边界盒，直接支撑 §6.4 与 [layout.md](layout.md) §6 的实测几何一致性比对。
- **严格限缩的操作系统底座接入（OS Plumbing）**：除上述数据面摆放、叶子测量与只读几何查询外，通道 A 在移动端仅保留以下必须由操作系统提供的底层能力，严禁借平台适配之名替换控件视觉或篡改布局语义：
  1. **原生输入法（IME）与编辑核心**：文本输入控件保留平台原生编辑核心以承载组合输入、候选框定位、系统选区手柄与剪切板菜单，外框几何与样式仍遵循 iOS 视觉契约（与 [host-protocol.md](host-protocol.md) §5–§6 一致）；
  2. **无障碍服务桥接**：将 SwiftUI 语义标签、角色、数值、状态与操作映射到 Android 与 HarmonyOS 屏幕朗读服务；
  3. **安全区与边到边（Edge-to-Edge）**：将系统状态栏、底部导航条、屏幕挖孔与软键盘遮挡区域实时注入 SwiftUI 安全区环境；
  4. **系统返回手势**：将系统返回手势按 §5.4 优先级链路由至顶层模态层关闭或 `NavigationStack` 退栈，根页未拦截时交还系统默认行为；
  5. **基础系统能力**：剪贴板读写、外部 URL 打开、系统深浅色与字体尺度变更监听、以及驱动 Layer 3 动画的显示刷新帧时钟。

### 3.2 旧双风格启发式路径退役规则（存量待退役路径）

既有通过构建或运行配置（`ANDROID_UI_STYLE`、`HARMONY_UI_STYLE` 及对应运行时风格切换开关）在同一棵 `SwiftUI` 视图树上启发式切换为 Android Material 3 或 HarmonyOS ArkUI 控件与导航形态的机制，正式标记为**存量待退役路径（Deprecated / Targeted for Retirement）**：

1. **特性冻结**：严禁在 `ANDROID_UI_STYLE` 或 `HARMONY_UI_STYLE` 的非 iOS 启发式分支中新增组件映射、导航转场补丁或平台样式特判；所有面向 Android / HarmonyOS 原生体验的新能力一律归口通道 B（`SwiftCompose` 与 `SwiftArkUI`）。
2. **默认语义收敛**：`SwiftUI` 通道的规范行为收敛为单一的 iOS 1:1 复刻；旧配置开关仅作为存量工程过渡兼容保留，待既有示例与调用方完成迁移后整条启发式分支连同配置开关一并删除。
3. **验证基线单轨化**：通道 A 的视觉、几何与交互回归门禁仅针对 iOS 1:1 参照维护基线，不再为非 iOS 启发式风格投入或维护双套视觉基线。

## 4. `SwiftCompose` 与 `SwiftArkUI`：白名单驱动的双端成对生成器契约

### 4.1 上游声明源

两个原生工具包通道分别以固定版本锚定的官方机器可读声明作为唯一上游输入源：

| 通道 | 上游声明源 | 提取内容 |
| --- | --- | --- |
| `SwiftCompose` | 固定版本锚定的 Jetpack Compose / Material 3 公开 API 声明元数据 | `@Composable` 组件与重载签名、参数类型与默认值、枚举与密封配置类型、`Modifier` 链式扩展 |
| `SwiftArkUI` | 固定版本锚定的 HarmonyOS SDK ArkUI 公开 `.d.ts` 声明文件 | 组件构造签名、链式属性方法、事件回调负载类型、系统枚举与结构化选项接口 |

上游声明源的版本标识与内容哈希必须锁入清单元数据；解析器仅消费稳定公开声明，自动排除内部注解、实验标记与已废弃符号。

### 4.2 清单驱动的精选白名单（Manifest-Driven Curated Allowlist）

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
  5. 需接入 §4.4 手写边界时的显式覆盖声明（`manual override`）。
- **未列默认拒绝与漂移即失败**：未列入白名单的上游符号一律不生成；若白名单条目引用的上游符号已删除、改名或参数类型不兼容，生成器必须**立即报错退出**，严禁静默跳过或退化为弱类型透传。

### 4.3 双端成对代码生成产物与模式指纹校验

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

### 4.4 手写边界（Hand-Written Boundaries）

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

## 5. 状态、事件与系统边界契约

### 5.1 Swift 拥有单一响应式状态源

- 两个移动通道的业务状态、视图局部状态与可观察模型均由 Swift 侧统一持有，复用同一细粒度依赖追踪基座。
- 状态变更仅在所属根渲染器的序列化主调度上下文中合批求值，遵循 [performance.md](performance.md) §2 的重入求值收敛上限（单次提交最多合批 **8** 轮合法重入更新即强制停止），按 [performance.md](performance.md) §6.2 产出 `noop / delta / full` 三态批次（并在节点数 `≥ 8` 且变更率 `≥ 70%` 时自动回退 `full`），经线程安全队列交付宿主主线程应用。
- **批次应用事务原子性**：宿主应用任意 `delta` 或 `full` 批次必须满足原子提交语义；若解码失败或状态不一致，宿主严禁遗留半更新节点树，须回滚或失效本地基线，对可恢复的代次/基线失步请求 `full` 全量重同步，对不可恢复的编解码/模式故障中止会话并上报结构化致命错误。
- 后台异步任务对状态的写入必须切回主调度上下文合批提交，禁止多线程并发改写同一根渲染器的状态表或绕过批次顺序直接驱动宿主视图。

### 5.2 受控值回写、输入法卫生与呈现态竞态消解

针对同时受 Swift 状态控制与用户高频原生交互驱动的组件，双端必须遵守以下闭环契约：

1. **受控值回写与回声环路防护（Controlled Value Write-Back）**：
   - 适用于文本输入、开关、滑块（含多值区间滑块）、单/多选、分页索引等受控组件。
   - 本地编辑序号 `localEditSeq` 与确认序号 `ackEditSeq` 严格按三元组 **`(sessionEpoch, nodeId, propId)`** 独立维护，既避免多受控属性控件（如区间滑块的起止值）相互误杀确认序号，又避免宿主重建（`sessionEpoch` 递增）后旧代次序号污染新会话。
   - 用户在原生控件触发输入时，宿主递增对应 `(sessionEpoch, nodeId, propId)` 的 `localEditSeq` 并上报 `(sessionEpoch, nodeId, propId, eventKind, newValue, localEditSeq, isComposing)`。
   - Swift 侧处理事件后下发属性更新时附带 `ackEditSeq` 与单调递增的强覆写状态修订号 `stateRev`；宿主按同一 `(sessionEpoch, nodeId, propId)` 记录已应用的 `lastAppliedOverrideRev`：
     - 当 `ackEditSeq < currentLocalEditSeq` 且属于正常回声同步（`forceOverride = false`）时，宿主**忽略该过期回写**，防止覆盖用户持续键入的字符或导致光标回弹；
     - 当 Swift 侧因业务格式化、截断、校验或显式清空主动改写值时，递增 `stateRev` 并下发 `forceOverride = true`；宿主**仅在 `stateRev > lastAppliedOverrideRev` 时**执行强制同步并更新 `lastAppliedOverrideRev = stateRev`，防止 `≥ 70%` 触发的 `full` 全量快照重同步或无关兄弟变更重复重放历史强覆写而抹掉用户新输入；
   - 宿主在响应 Swift 下发批次编程式写入原生控件值时，必须抑制自身的 `onChange` 反向事件上报，从根源阻断 `Swift → Host → onChange → Swift` 回声死循环。
2. **输入法组合态保护（IME Composition Hygiene）**：
   - 文本变更上行事件必须携带 `isComposing` 标记，指示原生编辑器当前是否处于未上屏组合输入态（composing region active）。
   - 当 `isComposing == true` 时：宿主不得以普通回声同步打断组合态或重置选区光标，Swift 侧的常规输入校验与格式化亦不得下发 `forceOverride = true`；仅显式外部重置（如用户点击清空按钮、表单重置）或控件卸载允许安全终止组合态并应用新值。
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

### 5.3 稳定节点身份、增量差分与防过期事件

1. **稳定身份**：结构化视图路径与显式数据键共同决定节点 `nodeId`（对齐 [performance.md](performance.md) §3.1）；原生虚拟列表（Compose `LazyColumn` / `LazyRow`、ArkUI `LazyForEach` / `ForEach`）的每一项必须绑定稳定且唯一的业务键，严禁以易变位置下标充当跨帧复用身份。
2. **宿主不可变引用缓存与会话代次恢复**：
   - 宿主应用 `delta` 批次时仅替换变更节点的不可变快照与变更容器子序，未变节点保持原对象引用，使原生框架以 `O(1)` 引用比较跳过未变子树重组；
   - 当宿主因系统配置变更、页面重建或后台回收丢失内存节点树时，必须递增 `sessionEpoch` 并请求 `full` 全量快照重同步；接收端检测到基线缺失或 `sessionEpoch` 不匹配时，严禁在空树/旧树上应用 `delta` 或接受 `noop`（对齐 [performance.md](performance.md) §6.2）。
3. **飞行中事件防过期（Anti-Stale Event Guard）**：
   - 宿主发往 Swift 的所有交互事件必须携带 `(sessionEpoch, nodeId, handlerToken)`。
   - 若到达 Swift 侧时会话代次已过期、节点已卸载或事件句柄令牌已替换，运行时必须立即丢弃该事件，严禁触发已销毁子树闭包或操作已释放控制器。

### 5.4 移动系统边界不变量

通道 A 与通道 B 在移动端均须满足以下统一的操作系统边界契约：

1. **边到边（Edge-to-Edge）与动态安全区**：窗口默认启用边到边绘制，状态栏、手势导航条、屏幕挖孔/折痕及软键盘（IME）动态遮挡区域均作为结构化边距实时上报并驱动内容避让，禁止写死固定像素高度。
2. **系统栏前景亮度同步**：状态栏与导航栏图标的前景深浅模式必须随当前页面有效明暗主题或显式栏样式实时同步，保证高对比可读性，页面切换或深浅色切换后不得残留旧亮度状态。
3. **IME 避让单源性**：同一视图层级仅允许单一机制处理软键盘避让（通道 A 由安全区环境统一避让；通道 B 由原生 Insets / 避让修饰符统一处理），严禁宿主窗口自动缩放与内容内边距避让叠加导致双倍留白。
4. **系统返回手势仲裁链**：系统返回手势严格按以下顺序逐级仲裁：
   - 活跃文本选区或软键盘收起；
   - 顶层模态层（Menu / Dialog / Alert / Sheet）关闭；
   - 当前导航栈退栈或页面显式注册的返回拦截器；
   - 交还操作系统默认返回/退出行为。
   任何处于根页且无活跃模态或拦截器的状态必须放行系统返回，严禁无条件吞没。
5. **无障碍与系统环境联动**：两通道均实时响应系统深浅色切换与系统字体缩放变更；通道 A 完整桥接语义树到系统读屏，通道 B 保留原生控件无障碍行为并透传显式语义覆盖修饰符。

## 6. 自动化验证门禁

以下四类门禁构成移动端双通道架构的持续验证闭环，所有改动须通过受影响门禁方可合入：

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
4. **`SwiftUI` 通道 iOS 1:1 视觉与交互回归门禁**：
   - 几何一致性沿用 [layout.md](layout.md) §6 的实测逻辑边界盒比对基线；
   - 控件外观与核心交互（导航栏、标签栏、分组列表、表单输入与 IME 避让、开关/滑块/选择器、底部表单/警告框、系统返回手势退栈）以 iOS 1:1 表现为唯一对照基线；
   - 门禁显式验证默认 `SwiftUI` 路径不受已标记待退役的 `ANDROID_UI_STYLE` / `HARMONY_UI_STYLE` 非 iOS 启发式分支污染。

## 7. 刻意取舍（Why Not）

- **为什么将移动端拆分为 `SwiftUI` 与 `SwiftCompose` / `SwiftArkUI` 两条正交通道，而不是继续在 `SwiftUI` 内部维护 `ANDROID_UI_STYLE` / `HARMONY_UI_STYLE` 启发式切换？**
  SwiftUI 的顺序敏感修饰符布局、导航语义与控件组合模型与 Jetpack Compose / ArkUI 存在根本差异；在同一棵树上用启发式分支同时拟合 iOS 复刻与平台原生规范，既破坏 `SwiftUI` 跨端几何可预测性，又无法还原原生工具包的完整组件、动效与交互模型。正交双通道让每条路径只对单一契约负责。
- **为什么 `SwiftCompose` / `SwiftArkUI` 绕过 Layer 3 布局引擎与手势控制面，而不是复用 [layout.md](layout.md) 的绝对定位容器？**
  通道 B 的核心价值是产出地道原生界面：原生测量协商、主题控件尺寸、涟漪与弹簧反馈、嵌套折叠工具栏以及系统无障碍焦点遍历均深度依赖目标工具包自身的布局与手势系统。若强行在 Layer 3 接管布局与手势，通道 B 将退化为失去原生特性的绝对定位画布。
- **为什么采用白名单驱动的双端成对代码生成，而不是盲目 100% 全量生成或纯手写双端桥接？**
  上游 API 中混杂大量无法跨边界表达的同步回调与平台内部对象，全量生成既会制造不可用接口和编译膨胀，也难以满足 ArkTS 严格静态类型要求；而纯手写双端分发器极易在高频迭代中发生编号、字段与枚举漂移。白名单 + 成对生成 + 模式指纹校验将手工维护收敛在少量控制器与矢量逃生舱上，同时锁死双端一致性。
- **为什么在通道 B 中保留手写的平台无关矢量逃生舱，而不是强制图标全部使用平台私有资源？**
  上层跨平台组件库与应用常需在不同平台上复用同一套矢量图标或自定义轻量图形，同时保持外层按钮、列表与导航 100% 原生。严格限定为叶子绘制原语的矢量逃生舱即可满足这一需求，而不会破坏通道 B 零自绘控件的边界。

## 8. 未决问题

- 通道 B 跨边界增量批次的底层线格式选型（定长二进制帧 vs. 紧凑结构化缓冲）以及高频滚动观察回调的节流阈值，如何与 [performance.md](performance.md) §6.2 保持统一的性能度量口径。
- 受控文本输入在高频键入期间同时叠加业务侧同步格式化（如号码分组或小数位限制）时，如何在不打断 IME 组合态的前提下定义跨 Android 与 HarmonyOS 一致的光标/选区重映射契约。
- 当上层应用需要在 `SwiftCompose` 或 `SwiftArkUI` 页面中嵌入少量外部第三方原生组件（如地图或视频播放器）时，自定义原生扩展槽位的白名单注册、模式指纹扩展与生命周期桥接如何对外开放。
- 存量 `ANDROID_UI_STYLE` 与 `HARMONY_UI_STYLE` 启发式分支在完成既有工程迁移并彻底移除后，构建系统是否对残留配置项给出显式废弃错误，以防旧工程静默切换默认外观。
