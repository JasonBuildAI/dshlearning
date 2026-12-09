# 从 Cordis 到模块化 Agent Harness

本文研究的是本仓库基于 DeepSeek Harness `dsh-v0.2.3-alpha.4` 精选的源码快照。版本锚点为提交 [`da0d9842537f4ce472691d53ad9467eaa5a0b0a8`](https://github.com/deepseek-ai/deepseek-harness/commit/da0d9842537f4ce472691d53ad9467eaa5a0b0a8)。目标是从 Cordis 的运行时机制出发，追踪 Profile 和 Bundle 如何变成一棵插件树，再解释 Service、Event、Plugin Lifecycle 如何支撑一个可替换、可组合、可诊断的 Agent Harness。

阅读本文时可以直接打开仓库中的对应源码。文中路径都指向同一个固定提交的精选副本。

## 1. 先建立全局模型

DeepSeek Harness 的“一切皆插件”不能只理解成功能放在不同 npm 包里。它同时包含四种可组合性。

1. 组合时可组合。Profile 选择有序 Bundle，Bundle 提供 Patch，Patch 按 entry id 修改配置树。
2. 激活时可组合。Loader 把 entry 导入成插件实例，插件声明所需 Service，满足依赖后才启动。
3. 运行时可组合。工具、模型适配器、策略和监听器通过可撤销 effect 注册到 Context 与事件总线。
4. 空间上可组合。`isolate()`、entry `isolate` 和 Group 让同一个 Service 名在不同子树绑定不同 Provider，从而支持 Session、Preset、租户或沙箱边界。

```mermaid
flowchart LR
  P[Profile<br/>选择 Bundle 与用户 Patch] --> B[Bundle<br/>npm 分发单元]
  B --> PA[Patch<br/>按 id 组合 entry]
  P --> PA
  PA --> I[Include<br/>文件树与热更新]
  I --> L[Loader<br/>创建与更新 entry]
  L --> C[Context 树<br/>服务查找与隔离]
  L --> F[Fiber<br/>每个插件实例的生命周期]
  F --> S[Service<br/>命名能力与 Provider]
  F --> E[Event<br/>观察、策略与中间件]
  S --> CAP[Agent / LLM / Session / FS / Shell / Tools]
  E --> CAP
```

控制面从 Profile 到 Patch 再到 Loader。运行面从 Fiber 进入 Service 和 Event。数据面则由插件自行拥有，Agent Harness 中的 Session 日志、工具结果和配置是最重要的持久事实。

源码入口如下。

- Profile 与 Bundle 的读取逻辑见 [profile.ts](source/packages/boot/app-boot/src/profile.ts)。
- 启动、审计与根 Include 的挂载见 [app-boot/index.ts](source/packages/boot/app-boot/src/index.ts)。
- Context 与代理式服务查找见 [context.ts](source/vendor/cordis/src/context.ts) 和 [reflect.ts](source/vendor/cordis/src/reflect.ts)。
- 插件实例状态机见 [fiber.ts](source/vendor/cordis/src/fiber.ts)。
- 事件分发见 [events.ts](source/vendor/cordis/src/events.ts)。
- entry 与文件树见 [loader/src/index.ts](source/vendor/loader/src/index.ts) 和 [include/src/index.ts](source/vendor/include/src/index.ts)。

## 2. Cordis 的六个运行时对象

### 2.1 Context

`Context` 同时是依赖容器和访问入口。普通属性读取经过 Proxy。受声明约束的 Service 访问会检查当前 Fiber 是否通过 `inject` 获得了该服务，而 `ctx.get()` 是显式的无注入探测接口。

`Context` 有三种构造子作用域的机制。

| 机制 | 改变什么 | 典型用途 |
|---|---|---|
| `extend(meta)` | 创建子 Context 并增加元数据 | 表达插件所属 Fiber、树节点或临时过滤器 |
| `isolate(name, label)` | 为某个 Service 名建立新的查找作用域 | Session 级 FS、Preset 级 Provider、测试替身 |
| `intercept(name, metadata)` | 为某个 Service 增加调用方可见的配置元数据 | 按子树改变策略而不替换实现 |

`isolate()` 的关键结果是服务查找会在新的 isolate 边界停止。子作用域不能偷偷回退到父作用域的同名 Service。只有该作用域中的 Provider 激活后，消费者才能再次启动。

源码依据见 [context.ts](source/vendor/cordis/src/context.ts) 和 [reflect.ts](source/vendor/cordis/src/reflect.ts) 中 `locate()` 的实现。

### 2.2 Plugin

Cordis 接受三种插件形态。

- 函数插件，签名为 `(ctx, config)`。
- 类插件，通过构造器接收 `(ctx, config)`。
- 带 `apply(ctx, config)` 的对象插件。

`ctx.plugin()` 不会在 Context 上永久挂一块功能。它创建一个 Fiber，并把插件声明的副作用记录到该 Fiber。同一可执行插件 callback 的所有运行实例共享一个 `Plugin.Runtime` 记录，但每个 `ctx.plugin()` 调用都有独立 Fiber 和独立配置。

这个区分非常重要。Plugin 是行为定义，Runtime 是 callback 的身份记录，Fiber 是某次运行的实例。删除一个 Fiber 不会自动删除同 callback 的其他 Fiber。

源码依据见 [registry.ts](source/vendor/cordis/src/registry.ts)。

### 2.3 Fiber

Fiber 是 Cordis 的生命周期与资源所有权单元。它记录以下状态。

| 状态 | 含义 | 是否运行插件主体 |
|---|---|---|
| `PENDING` | 仍在等待 `inject` 声明的服务 | 否 |
| `LOADING` | 正在激活或重新激活 | 正在执行 |
| `ACTIVE` | 已成功启动 | 是 |
| `FAILED` | 配置校验或插件主体抛错 | 否 |
| `UNLOADING` | 正在执行 disposer | 否 |
| `DISPOSED` | 实例已永久移除 | 否 |

Fiber 还持有依赖实现快照 `committed`、自己提供的实现 `provisions`、所有可逆副作用和用于诊断的 effect 标签树。`uid` 变为 `null` 后，它不能再创建 effect，也不能重新启动。

源码依据见 [fiber.ts](source/vendor/cordis/src/fiber.ts)。

### 2.4 Service

Service 是命名能力，不是任意全局对象。一个完整 Service seam 至少有三种角色。

- Service Definition 定义契约、方法和事件。
- Service Provider 实现契约，并由一个 Fiber 持有。
- Service Consumer 通过 `inject` 声明依赖，再使用 `ctx.<service>`。

`Service` 子类在构造时调用 `ctx.reflect.provide(name, this)`，因此 Provider 的实现会自动绑定当前 Fiber。Fiber 卸载时，绑定也会撤销。Provider 不直接通知每个消费者，它通过 reflect 层重新评估依赖该 Service 的 Fiber。

源码依据见 [service.ts](source/vendor/cordis/src/service.ts) 和 [reflect.ts](source/vendor/cordis/src/reflect.ts)。

### 2.5 Event

Event 是另一个可逆注册面。事件名和签名通过 TypeScript declaration merging 进入 `Events`，监听器通过 `ctx.on()` 注册，并自动绑定当前 Fiber。

Service 适合“谁提供某种稳定能力”。Event 适合“某个动作发生时，谁观察、包裹或决定”。两者不能互相替代。

源码依据见 [events.ts](source/vendor/cordis/src/events.ts)。

### 2.6 Registry

Registry 负责插件形状归一化、Runtime 共享和 Fiber 创建。它也是可诊断性的重要入口，因为所有活动 Fiber 都能按插件 callback 枚举。

Registry 不管理业务 Service，也不管理 entry 配置文件。Service 查找在 reflect 层，entry 的增删在 Loader 层，三者责任不同。

源码依据见 [registry.ts](source/vendor/cordis/src/registry.ts)。

## 3. Plugin Lifecycle

### 3.1 激活条件

插件能否激活取决于两个条件。

1. 配置通过插件声明的 `Config` 校验。
2. `inject` 声明的所有 Service 在对应 isolate 作用域中都有可用实现。

依赖计算不是一次性的启动排序。Fiber 根据依赖实现的 `uid` 生成 epoch。任一依赖实现被替换，epoch 就会变化。epoch 从未激活值变成有效值会触发 reload，从有效值变成缺失值会触发 unload，从一个有效实现换到另一个实现会先 unload 再 reload。

```mermaid
stateDiagram-v2
  [*] --> PENDING
  PENDING --> LOADING: 所有 inject 可用
  LOADING --> ACTIVE: 插件主体成功
  LOADING --> FAILED: 配置或主体抛错
  ACTIVE --> UNLOADING: 依赖变化、禁用、更新或销毁
  UNLOADING --> PENDING: 依赖缺失
  UNLOADING --> LOADING: 新依赖组合可激活
  PENDING --> UNLOADING: Fiber 被销毁
  FAILED --> LOADING: 显式 update() 或 restart()
  ACTIVE --> UNLOADING: dispose()
  UNLOADING --> DISPOSED: uid 清空且清理完成
```

状态图中的失败恢复有一个容易忽略的约束。`FAILED` Fiber 不会仅因依赖后来恢复而自动成功。`_error` 会抑制后续 epoch 恢复，调用方必须通过 `update()` 清除错误并触发新尝试。这让失败成为显式状态，避免一次异常被依赖抖动掩盖。

源码依据见 [fiber.ts](source/vendor/cordis/src/fiber.ts) 中的 `_refresh()`、`_setEpoch()`、`_reload()` 和 `update()`。

### 3.2 Effect 是生命周期协议

Cordis 中下列行为都应当进入 effect。

- `ctx.provide()`。
- `ctx.on()`。
- `ctx.accessor()`。
- `ctx.mixin()`。
- Timer、Watcher、连接和后台任务。
- `ctx.plugin(child)`。

插件主体可以直接返回一个 disposer，也可以返回 disposer 的 Promise 或迭代器。Generator effect 适合边创建资源边登记清理动作。

清理顺序需要精确区分。

- 同一个 `ctx.effect()` 内登记多个 disposer 时，该 effect 被撤销会按逆序执行。
- 一个 Fiber 的不同顶层 effect 在卸载时由 `Promise.all()` 并发撤销。
- 如果资源 A 必须先于资源 B 释放，应放进同一个 effect，或放进一个负责串行顺序的 disposer。

不要假设整个 Fiber 的所有副作用天然全局逆序释放。这个细节直接影响数据库连接、PTY 和控制通道的 teardown 正确性。

源码依据见 [fiber.ts](source/vendor/cordis/src/fiber.ts) 中 `effect()` 和 `_unload()`。

### 3.3 Dependent-safe Provider teardown

当 Provider Fiber 离开 `ACTIVE` 时，依赖它的 Consumer 会重新评估并开始卸载。但 Consumer 在 teardown 阶段仍可能需要读取 Provider 的 Service。于是 Cordis 使用 `committed` 和 `dependents` 建立释放屏障。

释放顺序如下。

1. Provider 从激活视图退出，阻止新的 Consumer 进入。
2. Consumer 得到依赖变化通知并开始卸载。
3. Consumer 在清理阶段仍能访问已 committed 的旧实现。
4. 最后一个 dependent 完成清理后，Provider 的 implementation 才真正释放。

```mermaid
sequenceDiagram
  participant P as Provider Fiber
  participant R as Reflect Registry
  participant C as Consumer Fiber
  participant I as Service Impl

  P->>R: 离开 ACTIVE
  R->>C: 依赖 epoch 失效
  C->>C: 开始 teardown
  C->>I: 清理阶段仍可调用旧 Service
  C-->>R: dependent 清理完成
  R->>I: dependents 为空
  I-->>P: 释放实现
  P->>P: 继续 Provider 清理
```

这个机制解决的是一次常见竞态。如果 Provider 先关闭资源，Consumer 的 teardown 会撞上“服务已经不存在”。Cordis 把服务可用性退出与资源物理释放拆成两个阶段。

源码依据见 [reflect.ts](source/vendor/cordis/src/reflect.ts) 中 `Impl.dependents`、`release` 和 `provide()`，以及 [fiber.ts](source/vendor/cordis/src/fiber.ts) 中 `_reload()`、`_unload()`。

### 3.4 更新与重启

`Fiber.update()` 先解析候选配置，再通过 `internal/update` waterfall 决定是否重启。监听器可以接管更新，例如只修改 volatile 引用而不重挂整个插件。

Loader 的 `Entry.update()` 还要比较 entry options。

- 普通配置变化会重挂 entry Fiber。
- 只发生 schema 标记为 `volatile` 的字段变化时，可以保留实例并更新稳定引用。
- 候选配置无效时，运行实例保持旧值。
- `disabled` 会让 entry 停止，但保留配置行。

这是热更新同时兼顾安全与低重启成本的关键设计。

源码依据见 [loader/src/config/entry.ts](source/vendor/loader/src/config/entry.ts) 和 [include/src/journal.ts](source/vendor/include/src/journal.ts)。

## 4. Service 的四种边界

### 4.1 Contract 与 Provider

Service Definition 应该表达稳定语义，不应把某个 Provider 的偶然实现细节泄漏给消费者。

以 FS 为例，[`@deepseek-ai/dsh-fs`](source/packages/fs/fs/src/index.ts) 定义抽象 `FileSystem extends Service`，并声明 `ctx.fs` 与 `fs/*` 事件。[`@deepseek-ai/dsh-fs-local`](source/packages/fs/fs-local/src/index.ts) 提供宿主机实现。Tool、Sandbox 和其他消费者通过 `ctx.fs` 工作。

替换 FS Provider 可以改变执行世界，而 Tool 的调用入口和大部分模型可见 API 保持不变。这正是 capability seam 的价值。

### 4.2 Consumer

Consumer 通常做三件事。

1. 在静态 `inject` 中声明 Service 依赖。
2. 在激活时读取 `ctx.<service>`。
3. 把自己新增的工具、提示词片段、路由或监听器登记为 effect。

FS 工具包就是典型 Consumer。[tool-fs/src/index.ts](source/packages/fs/tool-fs/src/index.ts) 注入 `tools`、`fs`、`systemPrompt` 和 `workingDirectory`，然后把工具定义注册到 Tool Service。

### 4.3 Policy

Policy 不应伪装成 Provider。它更适合事件 waterfall。

FS 的写入流程在真正写文件前分发 `fs/write-intent`。策略可以返回写入 intent，也可以调用 `next()` 接受无额外约束的默认行为。删除、编辑和观察分别使用同类或 `emit` 事件。

这样做保留了两个边界。Provider 仍然拥有文件语义和原子性。Policy 拥有授权、版本期望或观测约束。Tool 只负责把模型请求翻译成该 seam 的操作。

### 4.4 Composition

Composition 决定哪个 Definition、Provider、Policy 和 Consumer 同时存在。它是 Profile、Bundle 与 Patch 的领域，不属于任一业务插件。

```mermaid
flowchart LR
  D[Service Definition<br/>契约与事件] --> P[Provider<br/>具体执行世界]
  D --> C[Consumer<br/>工具、Agent、UI]
  P --> POL[Policy Event<br/>授权与决策]
  C --> RUNTIME[运行时调用]
  POL --> P
  CO[Composition<br/>Profile / Bundle / Patch] --> P
  CO --> C
  CO --> POL
```

### 4.5 隔离和 intercept

Service 名本身不是全局变量。它的解析由两层元数据决定。

- isolate map 决定读取哪个实现槽位。
- intercept map 决定调用方看到的策略配置。

Loader 的 isolate 插件支持 entry 局部 realm 和命名共享 realm。entry 的 `realm` 可让一组 Provider 与 Consumer 共处一个隔离域，而其他 entry 继续使用外层实现。

这类设计适用于以下场景。

- 每个 Agent 或 Session 使用独立工具注册表。
- 每个 Preset 使用不同 Sandbox Policy。
- 测试中替换 LLM Provider，不污染父 Context。
- 同一进程运行多个租户，互不看到对方的 FS 或 Session Service。

源码依据见 [loader/src/config/isolate.ts](source/vendor/loader/src/config/isolate.ts) 和 [service.ts](source/vendor/cordis/src/service.ts)。

## 5. Event 模型

### 5.1 五种分发模式

| 模式 | 同步或异步 | 顺序 | 返回值与短路 |
|---|---|---|---|
| `emit` | 同步派发，不等待 listener Promise | 注册顺序 | 忽略返回值 |
| `parallel` | 等待全部 listener | 并发 | 聚合 rejection |
| `serial` | 等待每个 listener | 顺序 | 首个 bail 值停止 |
| `bail` | 同步 | 顺序 | 首个 bail 值停止 |
| `waterfall` | 环绕调用 | 外层到内层 | 不调用 `next()` 即短路 |

`emit` 的同步异常不会阻止其他 listener，最后聚合为 `AggregateError`。listener 返回的 Promise 如果 rejection，会通过 listener 所属 Context 的 logger 报告，因为 `emit` 不等待它。

`waterfall` 是策略和控制流的核心。越早注册的 listener 位于外层，只有调用 `next()` 才继续到后面的 listener 与内置逻辑。它可以完成以下任务。

- 观察并委托。
- 改写参数后委托。
- 包裹下游结果。
- 在拥有决策权时短路。

```mermaid
sequenceDiagram
  participant Producer as 事件生产者
  participant L1 as 外层 Policy
  participant L2 as 内层 Observer
  participant Base as 默认逻辑

  Producer->>L1: waterfall(args, next)
  L1->>L1: 检查策略
  L1->>L2: next(args)
  L2->>Base: next(args)
  Base-->>L2: result
  L2-->>L1: result
  L1-->>Producer: 可包装或替换的结果
```

### 5.2 Listener 生命周期

`ctx.on()` 返回 disposer。Fiber 卸载时 listener 自动移除。事件分发使用 listener 列表快照，但派发前已标记 removed 的 hook 会被跳过。Waterfall 中遇到已移除 hook 会直接调用 `next()`。

这意味着插件重载不会留下旧 listener。旧实例也无法在重载后继续参与策略链。

### 5.3 Service 与 Event 的选择规则

选择 Service 的条件。

- 调用方需要稳定接口。
- 需要明确 Provider 所有权。
- 需要按作用域替换实现。
- 返回值是普通能力调用结果。

选择 Event 的条件。

- 多个旁观者关心同一个动作。
- 需要按层包裹决策。
- 需要插件在不替换 Provider 的情况下增加策略。
- 生产者不需要知道消费者集合。

不要把每个跨插件调用都改成事件。事件适合控制反转的观察点和策略点。Service 适合有身份、有生命周期、有实现替换语义的能力。

源码依据见 [events.ts](source/vendor/cordis/src/events.ts) 和 [cordis-primer.zh.md](source/docs/cordis-primer.zh.md)。

## 6. Profile、Bundle、Patch、Include、Loader

### 6.1 五层责任

| 层 | 拥有什么 | 不拥有什么 |
|---|---|---|
| Profile | 产品组合、用户覆盖、安装的外部 Bundle | 插件业务实现 |
| Bundle | 可发布的 Patch 集合与依赖声明 | 运行中的 Context |
| Patch | 按 id 插入或覆盖 entry 字段 | Service 生命周期 |
| Loader | entry tree、模块导入、配置校验、更新 | 业务能力语义 |
| Include | 文件读取、patch 应用、回写与刷新 | 插件主体执行 |

Profile 位于 `$DSH_HOME/profiles/<name>`。它的 `package.json` 通过 `dsh.profile.bundles` 声明有序 Bundle 列表。Profile 自己的 `cordis.patch.yml` 在 Bundle 层之后应用。

Bundle 是 npm 包。`package.json` 中的 `dsh.bundle.patch` 可以声明一个 Patch 文件或有序 Patch 文件列表。Bundle 负责分发组合层，不能与实际插件 Fiber 混为一谈。

### 6.2 组合链

```mermaid
flowchart TD
  E[空 entry 列表] --> L1[Bundle 1 的 Patch]
  L1 --> L2[Bundle 2 的 Patch]
  L2 --> L3[Profile cordis.patch.yml]
  L3 --> L4[启动参数或调用方 Patch]
  L4 --> C[最终 entry 列表]
  C --> INC[Include]
  INC --> LOAD[Loader]
```

实际实现中，`loadProfile()` 解析 Bundle 顺序并读取每个 Patch。`composeEntries()` 以空数组为根，按层扁平化 Patch，并调用与挂载相同的 `applyEntryPatches()`。`boot()` 随后把组合后的 Patch 交给根 Include。

源码依据见 [profile.ts](source/packages/boot/app-boot/src/profile.ts) 中 `loadProfileDirectory()`、`loadProfile()` 和 `composeEntries()`，以及 [app-boot/index.ts](source/packages/boot/app-boot/src/index.ts) 中 `boot()`。

### 6.3 Patch 的精确语义

Patch 不是深合并配置。它的行为如下。

- `insert` 向根或指定 group 追加 entry。
- 带 `id` 的非 insert Patch 按 id 修改已有 entry。
- `config` 是整体替换。
- 后续 Patch 可以继续修改前面 Patch 插入的行。
- group 的 `config` 被整体替换时，原有子 entry 随之消失。
- Patch 名称不匹配时会跳过并报警。
- `disabled` 保留行，但阻止该行和子项激活。

因此一个字段出现冲突时，解决方案是设计清晰的层所有权，不能依赖深度 merge 猜值。

源码依据见 [include/src/patch.ts](source/vendor/include/src/patch.ts) 中 `applyPatches()`。

### 6.4 Entry 与稳定性

entry 的 `id` 是组合与热更新的稳定身份。Loader 按 id 创建、更新、移动和移除 entry。每个 entry 有独立 Context，其插件 callback 最终创建一个 Fiber。

YAML 行顺序不等于激活顺序。`base` bundle 的注释明确说明 row order carries no load semantics。激活由 Service availability 决定。行顺序只影响阅读、Patch 定位以及列表的确定性。

entry 支持以下关键选项。

- `name` 指定模块。
- `config` 传给插件并经过 schema 校验。
- `inject` 增加 entry 级依赖与 intercept 配置。
- `disabled` 阻止 entry 和子项运行。
- `isolate` 为特定 Service 名建立局部或命名 realm。
- `group` 把一组 rows 作为树节点管理。

源码依据见 [loader/src/config/entry.ts](source/vendor/loader/src/config/entry.ts) 和 [loader/src/config/tree.ts](source/vendor/loader/src/config/tree.ts)。

### 6.5 Group

Group 让一组 entry 成为一个生命周期单元。`Group` 挂载自己的子 entry 列表，卸载时停止全部子项。它也与 `isolate` 配合，让一个 Provider 和它的 Consumer 在同一个局部服务域中。

普通 Loader group 与 `cordis:group` builtin 的区别在于文件组合方式。前者表示 entry tree 的嵌套列表，后者是能被配置直接引用的内置插件形态。app-boot 同时注册 `cordis:group` 与 `cordis:include`，避免配置树依赖宿主工作区的包解析位置。

源码依据见 [loader/src/config/group.ts](source/vendor/loader/src/config/group.ts)、[group/src/index.ts](source/vendor/group/src/index.ts) 和 [app-boot/index.ts](source/packages/boot/app-boot/src/index.ts) 中 `mountRootInclude()`。

### 6.6 Include 的持久化循环

Include 读取 YAML 或 JSON，应用自己的 Patch，再同步 entry tree。运行期对 entry 的修改通过 journal 记录，随后尽可能回写到文件。

并发编辑的处理原则是“文件冲突时文件优先”。当运行时 journal 与外部文件修改命中同一字段时，Include 丢弃冲突字段并记录诊断，让运行树跟随文件。

写入流程使用临时文件和 rename。读者不会看到半写文件。Windows 上目标文件被短暂锁住时，rename 会做有限重试。

热更新解析失败时，Include 记录错误并保留上一棵已经应用的可用树。后续有效修改仍能重新触发刷新。

源码依据见 [include/src/index.ts](source/vendor/include/src/index.ts) 和 [include/src/journal.ts](source/vendor/include/src/journal.ts)。

## 7. 从 `sdk-minimal` 追踪一个 Agent

`sdk-minimal` 是理解模块化 Harness 的最佳单文件入口。它没有继承 `dsh-base`。其 [cordis.patch.yml](source/packages/bundle/sdk-minimal/cordis.patch.yml) 只有一个完整 `insert`，从空树显式构造一个 SDK Agent。

### 7.1 关键 rows

| 责任 | 代表 entry | 观察点 |
|---|---|---|
| SDK 入口 | `sdk-app-startup` | 应用生命周期与 Profile 名称 |
| JSON-RPC | `sdk-jsonrpc-server` | 注入 `sdkAppStartup` 与 `loader` |
| 模型适配 | `llm-deepseek` | 环境变量决定 API key 和上下文窗口 |
| LLM 服务 | `llm` | 向 Agent 提供模型能力 |
| 文件能力 | `filesystem`、`tool-fs` | Provider 与 Consumer 分离 |
| Session | `session`、`sessions`、`session-data-persisted` | 内存事实与磁盘持久化分层 |
| 工具 | `tools`、`tool-registry-native` | 定义注册和模型可见工具 |
| Agent | `agent`、`agent-loop` | 运行控制器与 turn/step 生命周期 |
| Shell | `persistent-bash`、`persistent-pwsh` | 配置保留两行，平台决定哪一行可用 |
| 检查点 | `session-checkpoint-policy` | 模型请求和顶层工具前后的持久化边界 |

### 7.2 组装关系

```mermaid
flowchart TD
  START[sdk-app-startup] --> RPC[sdk-jsonrpc-server]
  KEY[llm-deepseek] --> LLM[llm]
  FS[fs-local] --> TOOLFS[tool-fs]
  TOOLS[tools] --> NATIVE[tool-registry-native]
  TOOLFS --> TOOLS
  SESSION[session-store] --> DATA[session-data-persisted]
  PERSIST[session-persistence-jsonl] --> DATA
  LLM --> LOOP[agent-loop]
  AGENT[agent] --> LOOP
  TOOLS --> LOOP
  SYSTEM[system-prompt] --> LOOP
  DATA --> LOOP
  LOOP --> RPC
  CHECKPOINT[session-checkpoint-policy] --> LOOP
  JOB[jobs-local] --> LOOP
```

图中箭头表达主要依赖和调用关系。真实激活顺序由每个插件的 `inject` 和 Provider 可用性决定。比如 [agent-loop/src/index.ts](source/packages/core/agent-loop/src/index.ts) 静态注入 `agents`、`sessions`、`llm`、`tools`、`systemPrompt`、`sessionProjections` 和 `sessionData`，缺少任意一项都保持 PENDING。

### 7.3 启动执行流

```mermaid
sequenceDiagram
  participant BIN as dsh 启动器
  participant BOOT as app-boot
  participant CTX as 根 Context
  participant LD as Loader
  participant INC as 根 Include
  participant P as 配置中的插件
  participant AUD as Startup Audit

  BIN->>BOOT: Profile 与 Patch 层
  BOOT->>CTX: new Context()
  BOOT->>CTX: provide dshHomePath / dshPath
  BOOT->>LD: ctx.plugin(Loader)
  BOOT->>INC: mountRootInclude()
  INC->>LD: 创建和更新 entry
  LD->>P: import 模块并 ctx.plugin()
  P-->>CTX: provide Service / register Event
  BOOT->>LD: await()
  BOOT->>AUD: auditStartupEntries()
  AUD-->>BOOT: required 成功或启动失败
```

`boot()` 的顺序是固定的。

1. 创建根 Context。
2. 安装 Loader 与宿主路径 Service。
3. 允许 `prepare` 做宿主初始化。
4. 挂载根 Include。
5. 等待 Loader 中所有导入和 Fiber 工作 settle。
6. 执行启动审计。

源码依据见 [app-boot/index.ts](source/packages/boot/app-boot/src/index.ts) 中 `boot()`。

### 7.4 启动失败策略

启动审计区分 required entry 与 optional entry。

- required entry 失败会拆除整个应用并抛出 `StartupError`。
- optional entry 失败会产生 warning，其他成功 sibling 继续运行。
- 等待 Service 的 optional entry 可以保留为 PENDING。
- required id 列表只约束树中实际存在且启用的 entry，因此 `sdk-minimal` 不挂载 PTC 或 Web row 时不会因这些 id 缺失而失败。

这套策略让产品组合可以删掉可选能力，同时保留关键 Agent 执行链的 fail-loud 行为。

源码依据见 [app-boot/index.ts](source/packages/boot/app-boot/src/index.ts) 中 `requiredStartupEntryIds` 和 `auditStartupEntries()`。

## 8. 模块化 Agent Harness 的参考架构

### 8.1 内核只保留组合原语

模块化 Harness 的机制内核应保持窄小。Cordis 已经提供了足够的基础机制。

- Context 与服务查找。
- Fiber 生命周期。
- Service 注册与隔离。
- Event 分发。
- Config schema 与 effect 清理。
- Loader entry tree 与文件后端。

Agent、LLM、Session、Tool、Sandbox、FS、MCP 和 Skill 都应作为领域插件存在。内核不应知道“什么是模型消息”或“如何执行 Bash”，否则新增能力会不断修改内核分支。

### 8.2 分清组合时和运行时所有权

| 对象 | 组合时所有者 | 运行时所有者 | 持久化所有者 |
|---|---|---|---|
| Profile | Harness home 与用户 | 启动器只读 | Profile 文件 |
| Bundle | npm 与安装树 | 无需运行实例 | package.json |
| Patch | Composition 层 | Include 与 Loader | Patch 文件 |
| Entry | Loader tree | Group 与 Entry | cordis.yml 或 Patch |
| Plugin 定义 | npm 模块 | Runtime 记录 | 无 |
| Plugin 实例 | 无 | Fiber | 由插件自行决定 |
| Service | Definition 包 | Provider Fiber | 通常无 |
| Session | Session Service | Agent Runtime | Session Store 与 backend |

所有权不清晰会产生双重写入。例如 Profile 文件和运行期 journal 都能改同一行，就必须明确冲突策略。DeepSeek Harness 选择文件优先，并输出冲突诊断。

### 8.3 能力 seam 的推荐拆分

每个能力建议先回答六个问题。

1. Contract 是什么。
2. Provider 拥有哪种执行世界。
3. Consumer 有哪些。
4. Policy 在 Provider 前还是 Consumer 后。
5. 什么状态需要持久化。
6. Provider 替换或卸载时如何保护 dependent。

以 FS 为例。

- Contract 负责稳定 target、读取、写入、原子语义与 FS 事件。
- Local Provider 负责宿主机 realpath、锁和物理 I/O。
- Sandbox Provider 可以在同一契约下限制执行世界。
- Tool 是 Consumer。
- `fs/write-intent` 等事件承载 Policy。
- Attachment 或 Session 数据负责各自持久化。

### 8.4 防止 Service 名变成全局变量

应同时使用三种约束。

- TypeScript declaration merging 提供静态名字。
- `inject` 声明运行时依赖。
- isolate 与 intercept 限制动态作用域。

若插件可以在任意位置 `ctx.get(name)` 后绕过依赖，Service 就退化为全局注册表。`ctx.get()` 应保留给探测、诊断、启动审计和受控宿主代码。业务 Consumer 应通过 `inject` 获得稳定语义。

### 8.5 注册必须可逆

所有跨插件贡献都应回答“Fiber 卸载时如何撤销”。

推荐的实现方式是让领域 Service 暴露 `register()` 并返回 disposer，再在插件中使用 `ctx.effect()` 包裹。Event listener、Tool、Prompt section、Model route、Session projection unit 和 Policy hook 都应遵循同一规则。

不要只从集合中删除注册项而不取消正在运行的任务。注册撤销与执行取消是两个不同问题，二者都需要处理。

### 8.6 Provider teardown barrier

所有有状态的 Provider 都应建立与 Cordis 类似的两阶段退出。

1. 先退出可发现状态，拒绝新 Consumer。
2. 等待现有 dependent 完成清理。
3. 再释放底层资源。

这比简单广播 “service unavailable” 更可靠。新请求不会进入旧 Provider，旧 Consumer 的 teardown 仍可访问旧实现。

### 8.7 配置验证与 volatile 字段

插件应提供 schema，让 Loader 在激活前验证配置并生成默认值。schema 同时能标记 volatile 引用，使高频变化的稳定引用无需重挂整个插件。

建议把配置分为三类。

- 结构配置，改变后需要重挂。
- 策略配置，可在事件中读取最新引用。
- Secret 引用，只保存来源，不把明文写进持久配置。

错误应指向配置文件和字段位置。Loader 已经为 entry 配置和 import failure 保留调用链。

### 8.8 失败恢复模型

建议明确区分四种失败。

- 配置校验失败，应阻止激活并给出字段位置。
- 依赖缺失，应保持 PENDING 并显示缺少的 Service。
- 插件启动失败，应进入 FAILED 并保留错误。
- 运行期事件或清理失败，应按事件模式聚合或记录。

失败后的恢复必须由明确控制动作触发。依赖恢复只解决可用性问题，不能证明一次坏配置或半初始化实例已经安全。

### 8.9 可诊断性

Cordis 和 Loader 已经提供了多种诊断锚点。

- Fiber 状态与 `internal/status`。
- 插件和 entry id。
- effect 标签树。
- Service missing 列表。
- entry 源文件位置。
- 配置校验 issue path。
- 启动 required 与 optional 分类。
- Include 的冲突日志。
- HMR 的依赖图和 reload 映射。

设计新 Harness 时应让这些信息贯穿 UI、日志和测试，而不是只在崩溃栈中出现。

### 8.10 HMR 与 Timer 为什么也在精选范围

HMR 本身不是 Agent 能力，却能展示 Loader、模块图与插件 identity 如何协作。[hmr/src/index.ts](source/vendor/hmr/src/index.ts) 追踪 Node module graph，只重载受影响的插件 entry，并复用 Runtime identity。

Timer 展示了一个小型 Service 如何把 timeout、interval、debounce 和 throttle 都变成 Fiber-owned effect。[timer/src/index.ts](source/vendor/timer/src/index.ts) 让定时器随插件卸载，避免悬挂回调。

Schemastery 提供配置 schema、默认值、volatile 元数据和 Standard Schema 适配。[schemastery/src/index.ts](source/vendor/schemastery/src/index.ts) 是理解 Loader 配置比较和校验的配套材料。

## 9. 源码阅读顺序

### 第一轮 运行时骨架

1. [cordis/src/context.ts](source/vendor/cordis/src/context.ts)
2. [cordis/src/registry.ts](source/vendor/cordis/src/registry.ts)
3. [cordis/src/fiber.ts](source/vendor/cordis/src/fiber.ts)
4. [cordis/src/reflect.ts](source/vendor/cordis/src/reflect.ts)
5. [cordis/src/events.ts](source/vendor/cordis/src/events.ts)
6. [cordis/src/service.ts](source/vendor/cordis/src/service.ts)

目标是能画出一次 `ctx.plugin()` 从创建 Fiber 到 ACTIVE、依赖变化后 UNLOADING、再次 ACTIVE 的完整路径。

### 第二轮 配置树

1. [loader/src/config/entry.ts](source/vendor/loader/src/config/entry.ts)
2. [loader/src/config/tree.ts](source/vendor/loader/src/config/tree.ts)
3. [loader/src/config/group.ts](source/vendor/loader/src/config/group.ts)
4. [loader/src/config/isolate.ts](source/vendor/loader/src/config/isolate.ts)
5. [include/src/patch.ts](source/vendor/include/src/patch.ts)
6. [include/src/index.ts](source/vendor/include/src/index.ts)
7. [include/src/journal.ts](source/vendor/include/src/journal.ts)

目标是能预测一条 Patch 如何改变 entry，以及文件与运行期同时修改时哪一方获胜。

### 第三轮 产品组合

1. [sdk-minimal/cordis.patch.yml](source/packages/bundle/sdk-minimal/cordis.patch.yml)
2. [base/cordis.patch.yml](source/packages/bundle/base/cordis.patch.yml)
3. [app-boot/src/profile.ts](source/packages/boot/app-boot/src/profile.ts)
4. [app-boot/src/index.ts](source/packages/boot/app-boot/src/index.ts)
5. [sdk-minimal/README.zh.md](source/packages/bundle/sdk-minimal/README.zh.md)

目标是能从一个 row 反推它由哪个 Bundle 提供、被哪个 Patch 修改、依赖哪些 Service、卸载时影响哪些 Consumer。

### 第四轮 能力 seam

1. [fs/src/index.ts](source/packages/fs/fs/src/index.ts)
2. [fs-local/src/index.ts](source/packages/fs/fs-local/src/index.ts)
3. [tool-fs/src/index.ts](source/packages/fs/tool-fs/src/index.ts)
4. [agent-loop/src/index.ts](source/packages/core/agent-loop/src/index.ts)
5. [capability-seams.zh.md](source/docs/capability-seams.zh.md)

目标是按照 Definition、Provider、Consumer、Policy、Composition 五种角色分析一个新插件。

## 10. 练习与评审清单

### 练习 1 追踪一个不可用依赖

把 `agent-loop` 的一个 inject 服务从组合中移除。预测结果，再对照启动审计检查它是否变为 PENDING、哪些依赖它的 row 受影响，以及 optional warning 与 required failure 如何分流。

### 练习 2 替换 FS Provider

设计一个 `fs-remote`。列出必须实现的契约方法、必须发出的 `fs/*` 事件、Tool Consumer 是否需要修改，以及 Provider teardown 为什么必须等待 dependent 清理。

### 练习 3 设计一个单决策事件

为工具调用增加 `tool/approval` waterfall。规定调用 `next()` 的语义、返回拒绝的语义、同步与异步 listener 的失败如何聚合，并说明哪些行为必须保持为 Service。

### 练习 4 构造隔离 Preset

用 Group 和 entry `isolate` 为一个 Agent Preset 建立独立 `tools` 或 `fs` realm。证明父作用域同名 Provider 不会被意外读取，并验证卸载后命名 realm 能被回收。

### 练习 5 预测配置热更新

给一个设置字段增加 `volatile` 标记。比较普通字段与 volatile 字段改变时的 Loader 行为，解释为什么 volatile 候选仍要通过配置解析和 schema 校验。

### 架构评审清单

- Service 名是否有明确 Definition 和稳定语义。
- Consumer 是否声明 inject，是否存在绕过依赖的任意全局读取。
- 每个 Provider 是否有 dependent-safe teardown。
- 每个注册是否随 Fiber 撤销。
- 跨插件观察点和策略点是否用对事件模式。
- 单决策事件是否明确 `next()` 和短路协议。
- 配置是否有 schema、默认值、字段位置和迁移策略。
- 高频配置是否适合 volatile，而不是无条件重挂。
- isolate 边界是否覆盖 Provider 和全部 Consumer。
- Profile、Bundle、Patch 是否保持层所有权，没有偷偷深合并。
- required 能力是否 fail loud，optional 能力是否能独立降级。
- 热更新失败是否保留上一棵可用树。
- 日志能否从用户现象追到 entry、Fiber、Service 和源文件位置。
- 测试是否覆盖缺依赖、Provider 替换、清理竞态和重复更新。

## 11. 结论

DeepSeek Harness 最值得学习的不是某个单独 Agent Loop 文件，而是下面这条完整因果链。

```text
Profile 选择组合
  -> Bundle 分发 Patch
  -> Include 生成 entry tree
  -> Loader 导入插件
  -> Fiber 管理依赖和副作用
  -> Service 提供可替换能力
  -> Event 承载观察与策略
  -> Agent Harness 实现领域行为
```

掌握了这条链，新增一个模型、工具、沙箱、Session backend、Skill 或产品 Profile 时，就能判断代码应该放在哪一层、状态应由谁拥有、失败如何恢复、卸载如何撤销，以及如何验证隔离没有泄漏。

本仓库是固定提交上的精选学习快照。需要完整构建、未选包和产品端时，请回到上游 monorepo。版本与恢复命令见 [UPSTREAM.md](UPSTREAM.md)。