# DeepSeek Harness 学习指南

这份指南围绕 `dsh-v0.2.3-alpha.4` 的源码组织，是 [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md) 之后的扩展学习路线。

先读主文档，建立 Profile -> Bundle -> Patch -> Loader -> Context/Fiber -> Service/Event 的全局模型。再按本文阶段阅读 Agent Loop、Session、Tools、LLM 和能力 seam。遇到插件生命周期、隔离、配置热更新或依赖释放问题时，回到主文档对应的源码章节。

## 全局模型

```mermaid
flowchart TD
  Profile[Profile] --> Bundle[Bundle 与 Patch]
  Bundle --> Tree[Cordis 插件树]
  Tree --> Agent[Agent Loop]
  Agent --> Prompt[System Prompt 与工具 Schema]
  Agent --> LLM[LLM Adapter 与流]
  Agent --> Tools[Tool Registry 与执行流水线]
  Agent --> Session[Session 事件日志]
  Session --> Store[Session Store 与持久化]
  Session --> Projection[Session Projection]
  Tools --> Capability[FS / Shell / Sandbox / Subagent / MCP]
  Projection --> Resume[恢复 / Fork / 压缩]
```

DeepSeek Harness 的核心学习价值在于，配置树、Agent 生命周期和模型可见状态都能沿同一条因果链追踪。学习时应持续回答三个问题。

- 这个能力在何时由哪个插件注册。
- 这个事实在何时进入 Session 日志，又如何投影到模型请求。
- 替换一个 Provider 后，哪些 Consumer 会随之改变。

## 第一阶段 读懂插件组合与启动

阅读顺序如下。

1. [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md)
2. `source/vendor/cordis/src/context.ts`
3. `source/vendor/cordis/src/fiber.ts`
4. `source/vendor/cordis/src/reflect.ts`
5. `source/vendor/loader/src/config/entry.ts`
6. `source/vendor/include/src/patch.ts`
7. `source/packages/bundle/sdk-minimal/cordis.patch.yml`
8. `source/packages/bundle/sdk-minimal/README.zh.md`
9. `source/packages/bundle/base/cordis.patch.yml`
10. `source/packages/boot/app-boot/src/profile.ts`
11. `source/docs/architecture.zh.md`
12. `source/docs/subsystems/boot.zh.md`

`cordis.patch.yml` 是学习全局结构的入口。`sdk-minimal` 的单个 insert 就是完整应用树，适合先在纸上画出服务依赖。随后对照 `base` 找出 Web、Headless、SDK 和 ACP 共享的产品基础。

需要掌握的层次如下。

- Profile 是 Harness home 中的具名组装。
- Bundle 是 Cordis 配置项和挂载代码的分发格式。
- Patch 按 id 替换配置或插入条目。
- 多个层依次叠加，最终形成运行时插件树。

练习。

- 列出 `sdk-minimal` 中所有注入关系，并画出从启动、LLM、Session、Tools 到 Agent Loop 的依赖方向。
- 选出三个可选插件，说明删除后模型可见行为如何变化。
- 对照 `base` 与 `sdk-minimal`，解释共享产品层和独立 SDK 组合的差异。

## 第二阶段 建立核心对象模型

阅读顺序如下。

1. `source/packages/core/agent/src`
2. `source/packages/core/tools/src`
3. `source/packages/core/system-prompt/src`
4. `source/packages/core/session/src`
5. `source/packages/core/scope/src`
6. `source/docs/subsystems/core.zh.md`
7. `source/docs/subsystems/tools.zh.md`
8. `source/docs/subsystems/system-prompt.zh.md`
9. `source/docs/subsystems/session.zh.md`

这一阶段先识别接口边界，再阅读实现。重点是 `Agent`、`Tool Registry`、`PromptAssembly`、`SessionEvent`、`SessionData` 和 `Scope` 的状态归属。

练习。

- 写出一个用户输入从 `Agent.send()` 到模型请求的完整对象变化。
- 找出哪些对象只存在于进程内，哪些事件会进入 Session 日志。
- 说明 `Scope` 如何限制注册项的生命周期，以及插件卸载时哪些注册会撤销。

## 第三阶段 精读 Agent Loop

阅读顺序如下。

1. `source/docs/agent-lifecycle.zh.md`
2. `source/packages/core/agent-loop/src/agent.ts`
3. `source/packages/core/agent-loop/src/inbox.ts`
4. `source/packages/core/agent-loop/src/assistant-stream.ts`
5. `source/packages/core/agent-loop/src/runtime-context.ts`
6. `source/packages/core/agent-loop/README.zh.md`
7. `source/packages/core/agent-loop/tests`

建议在 `agent.ts` 中搜索以下关键事件和边界。

- `turn/start`
- `agent/pre-step`
- `step/start`
- `agent/request`
- `agent/assistant-stream`
- `tool/call`
- `step/end`
- `agent/turn-stopping`
- `turn/end`

把每个事件归类为持久 Session 事件、实时 Agent 事件或能力事件。再用测试验证自己的理解，尤其是 `loop.spec.ts`、`cancel.spec.ts`、`resume.spec.ts`、`input-lifecycle.spec.ts` 和 `tool-calls.spec.ts`。

练习。

- 画出一轮包含两次工具调用的时序图。
- 解释一次模型请求失败后，哪些内容保留，哪些内容进入下一次尝试。
- 找出取消落在组装、请求和工具执行三个阶段时分别会发生什么。
- 对比空闲 Agent、维护阶段和运行阶段的 inbox 行为。

## 第四阶段 理解事件溯源、恢复与压缩

阅读顺序如下。

1. `source/packages/core/session-store/src`
2. `source/packages/core/session-data/src`
3. `source/packages/session/session-persistence-jsonl/src`
4. `source/packages/session/session-projection/src`
5. `source/packages/session/session-checkpoint-policy/src`
6. `source/packages/compaction/compaction-basic/src`
7. `source/packages/compaction/compaction-image-offload/src`
8. `source/docs/subsystems/persistence.zh.md`
9. `source/docs/subsystems/session-projection.zh.md`
10. `source/docs/subsystems/compaction.zh.md`

DeepSeek Harness 的关键原则是模型可见即已记录。模型请求必须能够从 Session 日志重建。恢复、fork、transcript 和压缩都依赖持久事件，而不依赖易失的内存对话数组。

练习。

- 从一份逻辑 Session 事件流手动推导模型消息历史。
- 找出 fork 时父前缀如何持久化，子 Session 如何继承事件。
- 说明 checkpoint 在哪些边界刷盘，以及硬中断后尾部事件可能处于什么状态。
- 对照压缩前后，列出被替换、保留和新增的事件。

## 第五阶段 学习工具体系

阅读顺序如下。

1. `source/docs/tool-execution-pipeline.zh.md`
2. `source/packages/core/tools/src/registry.ts`
3. `source/packages/core/tools/src/native-registry.ts`
4. `source/packages/core/tool-registry-native/src`
5. `source/packages/core/tool-registry-ptc/src`
6. `source/packages/fs/tool-fs/src`
7. `source/packages/shell/tool-bash-persistent/src`
8. `source/docs/cookbook/adding-a-tool.zh.md`

重点区分四种责任。工具定义描述模型可见 schema，注册表把定义挂到作用域，ToolStep 固定某次请求的可见工具集合，执行流水线负责 admitted call 的实际运行。

PTC 注册表进一步把工具暴露为程序调用能力。阅读 `ptc.ts`、`ptc-calls.ts`、`client.ts` 以及对应测试，比较它与 Native 注册在 schema、执行边界和 runtime 上的差异。

练习。

- 新增一个只读时间工具，追踪它如何进入 system prompt 和模型 schema。
- 在 `tools/pre-execute` 增加一个拒绝策略，并说明它是否会产生持久结果。
- 说明为什么某次步骤的工具列表需要快照，而不能在流式执行中随时变化。
- 对比 Native call 与 PTC program call 的错误传播方式。

## 第六阶段 学习模型适配与流式协议

阅读顺序如下。

1. `source/packages/llm/llm/src`
2. `source/packages/llm/llm-deepseek/src`
3. `source/packages/llm/llm-retry/src`
4. `source/packages/llm/token-meter/src`
5. `source/docs/subsystems/llm-streaming.zh.md`
6. `source/docs/cookbook/adding-an-llm-adapter.zh.md`

跟踪 `prepared call`、assistant stream frame、assistant attempt、assistant message、retry 和 token 统计之间的关系。模型适配器负责提供方协议，Agent Loop 负责生命周期与持久化，二者边界应保持清晰。

练习。

- 列出从 provider chunk 到持久 assistant message 的转换步骤。
- 找出 retry 复用的数据，以及每次 attempt 新增的数据。
- 构造一个流中错误，说明 attempt 事件和后续 retry 如何写入 Session。
- 解释 model selection 为什么在 step 内保持不变。

## 第七阶段 学习能力 seam

建议按以下顺序阅读。

1. `source/docs/capability-seams.zh.md`
2. `source/packages/fs/fs/src`
3. `source/packages/fs/fs-local/src`
4. `source/packages/shell/shell/src`
5. `source/packages/subprocess/subprocess/src`
6. `source/packages/sandbox/sandbox/src`
7. `source/packages/subagent/subagent/src`
8. `source/docs/subsystems/filesystem.zh.md`
9. `source/docs/subsystems/shell.zh.md`
10. `source/docs/subsystems/subprocess.zh.md`
11. `source/docs/subsystems/sandbox.zh.md`
12. `source/docs/subsystems/subagent.zh.md`

每个 seam 都按 Service Definition、Service Provider、Consumer 三角色阅读。FS 与进程提供方共享执行世界，因此替换它们会影响工具、Shell、Terminal 甚至 LSP 的实际执行环境。

练习。

- 为 FS 定义一个远程 Provider，列出需要实现的方法和需要发出的事件。
- 解释 Sandbox Policy 如何影响 argv 或文件访问，而不修改工具 schema。
- 对比进程内 fork subagent 与未来独立进程 provider 的生命周期要求。
- 找出 subagent 通信、取消和收件箱等待分别依赖哪些事件。

## 第八阶段 学习扩展与生态能力

阅读顺序如下。

1. `source/docs/cordis-tutorial/index.zh.md`
2. `source/packages/extensions/tool-cordis/src`
3. `source/packages/preset/agent-preset/src`
4. `source/packages/mcp/mcp-client/src`
5. `source/packages/mcp/mcp-resources/src`
6. `source/packages/skill/skill/src`
7. `source/packages/skill/tool-skill/src`
8. `source/docs/subsystems/mcp.zh.md`
9. `source/docs/subsystems/skills.zh.md`
10. `source/docs/cookbook/extension-cookbook.zh.md`

这一阶段关注如何把外部能力纳入同一条工具和 Session 事实链。MCP、Skill、Subagent 和 Cordis 工具有不同协议，但都应回答注册、权限、模型可见性、执行、持久化和卸载这几类问题。

练习。

- 写一个 Cordis 插件，在加载时注册工具，在卸载时验证注册被撤销。
- 为 MCP server 增加一条配置，追踪工具、资源和提示词如何进入模型上下文。
- 说明 Skill 发现与 Skill 执行的责任分离。
- 为一个 Agent Preset 隔离某类服务，并验证作用域不会泄漏到其他 Session。

## 第九阶段 用测试反推设计

精选包保留了大量测试。测试比 README 更精确地表达边界条件。

优先阅读以下文件。

- `source/packages/core/agent-loop/tests/loop.spec.ts`
- `source/packages/core/agent-loop/tests/request-reconstruction.spec.ts`
- `source/packages/core/agent-loop/tests/resume.spec.ts`
- `source/packages/core/agent-loop/tests/cancel.spec.ts`
- `source/packages/core/session-store/tests/message-projections.spec.ts`
- `source/packages/core/session-store/tests/tool-history.spec.ts`
- `source/packages/core/tools/tests/registry-composition.spec.ts`
- `source/packages/core/tool-registry-ptc/tests/ptc-calls.spec.ts`
- `source/packages/session/session-persistence-jsonl/tests`
- `source/packages/boot/app-boot/tests/profile.spec.ts`

建议任选一个测试，执行以下反向分析。

1. 识别被测的外部行为。
2. 找出测试注入的最小插件集合。
3. 记录关键事件的顺序。
4. 修改一个状态转移，预测最先失败的断言。
5. 回到实现，验证预测。

## 完成标准

完成主线后，应能独立回答以下问题。

- 一个模型可见事实为什么必须存在于 Session 日志。
- 一次 Agent turn 如何跨多个 step 直到不再欠下工作。
- 工具 schema 如何进入 prompt，工具调用如何进入持久日志。
- Profile 与 Patch 如何改变运行时能力。
- FS、Shell、Sandbox、Subagent 为什么适合做成 seam。
- fork、resume、compaction 如何依赖同一事件源。
- 新插件应挂到哪个扩展点，生命周期和卸载行为如何处理。

达到这些标准后，建议回到完整上游 monorepo，从根级构建、Web App、SDK transport 和发布流程继续扩展。