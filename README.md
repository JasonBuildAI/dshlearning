# DeepSeek Harness 源码精读

这是一份面向 Agent Harness 工程学习的中文精选源码快照，来源于
[`deepseek-ai/deepseek-harness`](https://github.com/deepseek-ai/deepseek-harness)
标签 `dsh-v0.2.3-alpha.4`，对应提交
[`da0d9842537f4ce472691d53ad9467eaa5a0b0a8`](https://github.com/deepseek-ai/deepseek-harness/commit/da0d9842537f4ce472691d53ad9467eaa5a0b0a8)。

开始阅读请直接进入 [LEARNING_GUIDE.md](LEARNING_GUIDE.md)。

## 为什么选择这个版本

`dsh-v0.2.3-alpha.4` 是调研时可见的最新发行标签。它同时覆盖了 DeepSeek Harness 最值得学习的几个层次。

- Cordis 插件化的组合方式，包括 Service、类型化事件与可逆副作用。
- Profile、Bundle 与 Patch 的启动装配，以及从空树构造 Agent 的 `sdk-minimal`。
- Agent Loop 的 turn、step、模型流、工具调用、取消、恢复与 fork 生命周期。
- 以 Session 事件日志作为模型上下文事实来源的设计。
- Native 与 PTC 两套工具注册方式，以及工具执行流水线。
- LLM adapter、文件系统、Shell、Sandbox、Subagent、MCP、Skill、Compaction 等能力 seam。
- 中文架构文档、Cordis 教程、Cookbook 和大量行为测试。

同版本的关键入口见
[`sdk-minimal/cordis.patch.yml`](source/packages/bundle/sdk-minimal/cordis.patch.yml)
和
[`architecture.zh.md`](source/docs/architecture.zh.md)。

## 推荐主线

1. 先从 `sdk-minimal` 的完整配置树建立全局地图。
2. 再读 `app-boot` 的 Profile 解析，理解配置如何形成运行时插件树。
3. 沿着 Agent Loop 跟踪 `turn/start`、`step/start`、模型流、工具调用和 `turn/end`。
4. 用 Session 事件日志解释上下文、重试、恢复、fork 和压缩。
5. 对比 Native 与 PTC 工具注册，理解模型可见能力和实际执行能力如何连接。
6. 最后阅读 FS、Shell、Sandbox、Subagent、MCP 与 Skill，提炼可替换能力 seam。

详细章节和练习见 [LEARNING_GUIDE.md](LEARNING_GUIDE.md)。

## 仓库结构

```text
README.md
LEARNING_GUIDE.md
UPSTREAM.md
NOTICE.md
LICENSE
THIRD_PARTY_NOTICES.md
source/
  README.md
  README.zh.md
  THIRD_PARTY_NOTICES.md
  docs/
  packages/
metadata/
  upstream.json
  selection.json
  source-files.sha256
scripts/
  verify-snapshot.ps1
```

`source/` 保留上游的相对目录结构，方便与原仓库路径、源码链接和文档互相映射。

## 精选范围

源码包覆盖以下主题。

| 主题 | 主要路径 |
|---|---|
| 组合与启动 | `source/packages/bundle`、`source/packages/boot/app-boot` |
| Agent 接口与循环 | `source/packages/core/agent`、`source/packages/core/agent-loop` |
| 工具与模型能力 | `source/packages/core/tools`、`tool-registry-native`、`tool-registry-ptc` |
| System Prompt | `source/packages/core/system-prompt` |
| Session 与持久化 | `source/packages/core/session*`、`source/packages/session` |
| LLM 流与重试 | `source/packages/llm` |
| 文件、Shell 与进程 | `source/packages/fs`、`shell`、`subprocess`、`terminal` |
| 隔离与策略 | `source/packages/sandbox` |
| 子 Agent | `source/packages/subagent` |
| 扩展能力 | `source/packages/mcp`、`skill`、`preset`、`extensions/tool-cordis` |
| 上下文管理 | `source/packages/compaction`、`attachment`、`token-meter` |

每个精选包保留原始 `src`、测试、README、locale 和包级配置。测试是学习行为契约的重要材料。

## 文档范围

已选源码文档包括架构、开发、Agent 生命周期、能力 seam、事件生产者与消费者、工具执行流水线、Cordis 教程、Cookbook，以及 Core、Tools、Session、LLM Streaming、Boot、FS、Shell、Subagent、Sandbox、MCP、Skill、Compaction 等子系统说明。

## 快照边界

本仓库以源码阅读和可追溯性为目标。完整构建所需的根级 pnpm 工作区、未选包、产品 UI、桌面端、Web 客户端、发布流水线与生成目录未纳入精选范围。需要运行完整项目时，请以上游 monorepo 的构建说明为准。

版本、提交、选择范围和来源记录见 [UPSTREAM.md](UPSTREAM.md) 与 [metadata/upstream.json](metadata/upstream.json)。

## 来源校验

`metadata/source-files.sha256` 覆盖 `source/` 下的全部文件。可在仓库根目录运行：

```powershell
pwsh -File .\scripts\verify-snapshot.ps1
```

校验通过后会输出已核验文件数量。

## 许可

上游源码采用 MIT License。原始许可与第三方声明分别保存在 [LICENSE](LICENSE) 和 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。归属与改动说明见 [NOTICE.md](NOTICE.md)。