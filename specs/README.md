# 规范目录

本目录定义 CrossSwift 的实现无关架构契约、布局语义、宿主协议与性能不变量。所有运行时与各平台宿主实现均以此作为设计与评审基线。

工程栈选型、目录结构与构建说明见 [docs/ARCHITECTURE-ZH.md](../docs/ARCHITECTURE-ZH.md)；与原生参考行为的存量差异见 [docs/DIVERGENCES-ZH.md](../docs/DIVERGENCES-ZH.md)。

## 规范清单

| 规范 | 回答的问题 | 状态 |
| --- | --- | --- |
| [architecture.md](architecture.md) | 四层架构模型、层间依赖方向、单一渲染主干与跨仓库职责边界 | 现行规范 |
| [layout.md](layout.md) | 唯一布局权威、结构化叶子测量、三类宿主容器与跨端几何一致性门禁 | 现行规范 |
| [host-protocol.md](host-protocol.md) | 唯一共享宿主协议、控制面与数据面切分、事件坐标系、弹层边界与样式分级 | 现行规范 |
| [performance.md](performance.md) | 渲染管线预算、复杂度不变量、缓存/复用池策略、输入响应与基准门禁 | 现行规范 |
| [swiftui.md](swiftui.md) | Apple 视觉基准、SwiftUI 布局及移动宿主 | 现行规范 |
| [swiftcompose.md](swiftcompose.md) | Android 原生组件、构建和生命周期 | 现行规范 |
| [swiftarkui.md](swiftarkui.md) | HarmonyOS 原生组件、构建和生命周期 | 现行规范 |
| [ui-bridge.md](ui-bridge.md) | 生成规则、跨语言协议、会话及回归验证 | 现行规范 |

## 阅读顺序

1. 先读 [architecture.md](architecture.md)，明确四层职责边界与禁止跨层旁路规则。
2. 涉及布局算法、文本/控件测量、滚动视口或虚拟列表，读 [layout.md](layout.md)。
3. 涉及宿主协议字段、事件上报、手势/焦点仲裁、弹层或样式边界，读 [host-protocol.md](host-protocol.md)。
4. 涉及求值缓存、对账跳过、控件池或帧耗时优化，读 [performance.md](performance.md)。
5. 根据应用导入的框架阅读 [SwiftUI](swiftui.md)、[SwiftCompose](swiftcompose.md) 或 [SwiftArkUI](swiftarkui.md)。修改后两者的共享编码与会话时，同时阅读 [UI Bridge](ui-bridge.md)。

## 维护约定

- **实现无关**：规范正文只定义架构分层、语义模型、协议契约与验收不变量，不绑定特定编程语言、第三方库或平台私有类名。
- **活文档**：架构或协议决策变更时同步更新对应规范正文；刻意放弃的方案以简短「刻意取舍（Why Not）」就地记录；未决问题保留在所属规范末尾，解决后直接改写正文并删除条目。
