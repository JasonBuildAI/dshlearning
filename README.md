# DeepSeek Harness Cordis 插件架构精读

这是一份面向 Agent Harness 工程师的精选源码学习仓库。源码来自
[`deepseek-ai/deepseek-harness`](https://github.com/deepseek-ai/deepseek-harness)
标签 `dsh-v0.2.3-alpha.4`，固定提交
[`da0d9842537f4ce472691d53ad9467eaa5a0b0a8`](https://github.com/deepseek-ai/deepseek-harness/commit/da0d9842537f4ce472691d53ad9467eaa5a0b0a8)。

主入口是 [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md)。这份文档从 Cordis 运行时源码出发，解释 Service、Event、Plugin Lifecycle、Profile、Bundle、Patch、Include 和 Loader 如何共同构成一个模块化 Agent Harness。

## 研究重点

- Cordis 的 `Context`、Plugin、Fiber、Service、Event 和 Registry。
- 服务依赖、隔离、intercept 与 dependent-safe teardown。
- 插件从 `PENDING` 到 `ACTIVE`、失败、重新加载和卸载的完整生命周期。
- `emit`、`parallel`、`serial`、`bail` 和 `waterfall` 的精确语义。
- Profile、Bundle 与 Patch 如何形成可分层覆盖的应用组合。
- 从 `sdk-minimal` 的完整配置树追踪一个 Agent 的启动过程。
- 模块化 Harness 的 Service seam、可逆注册、隔离、配置校验和故障恢复设计。

## 为什么选择这个版本

`dsh-v0.2.3-alpha.4` 是本次调研时可见的最新发行标签。这个版本同时具备以下学习条件。

- Cordis 核心源码与生命周期修补可以直接与研究材料对齐。
- Profile、Bundle、Patch、Include、Loader 和 Group 已经形成完整组合链。
- `sdk-minimal` 不依赖 `dsh-base`，一个 Patch 就能展示从空树构造 Agent 的全过程。
- Service 与 Event 在 FS、Agent Loop、Tool、Shell、Sandbox 等真实能力中都有可追踪的应用。
- 仓库保留了大量中文架构文档、教程和行为测试，可以沿实现与契约双向验证。

## 推荐阅读顺序

1. 阅读 [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md)，先建立组合、运行和状态的全景。
2. 阅读 `source/vendor/cordis/src`，掌握 Context、Fiber、Service 与 Event 的运行机制。
3. 阅读 `source/vendor/loader/src`、`source/vendor/include/src` 和 `source/vendor/group/src`，理解配置树与热更新。
4. 阅读 `source/packages/boot/app-boot/src/profile.ts` 与 `source/packages/boot/app-boot/src/index.ts`，追踪启动执行流。
5. 从 [sdk-minimal/cordis.patch.yml](source/packages/bundle/sdk-minimal/cordis.patch.yml) 反推每个 Agent 能力由哪些 row 和 Service 组成。
6. 用 FS 的 Definition、Provider 与 Consumer 作为第一个完整 seam 案例。
7. 继续阅读 Agent Loop、Session、Tools、LLM、Sandbox、Subagent、MCP 和 Compaction。
8. 使用 [LEARNING_GUIDE.md](LEARNING_GUIDE.md) 中的练习和测试索引做深入验证。

## 仓库结构

```text
README.md
PLUGIN_ARCHITECTURE.md
LEARNING_GUIDE.md
UPSTREAM.md
NOTICE.md
LICENSE
THIRD_PARTY_NOTICES.md
source/
  vendor/
    cordis/             Context、Fiber、Service、Event、Registry
    loader/             entry tree、导入、更新与 isolate
    include/            YAML/JSON、Patch、journal 与热刷新
    group/              嵌套 entry 生命周期
    hmr/                模块图、热重载与插件 identity
    timer/              可撤销定时器 Service
    schemastery/        配置 schema、校验与 volatile 元数据
  docs/                 上游架构、教程与子系统文档
  packages/             精选 Harness 包、测试和 README
metadata/
  upstream.json
  selection.json
  source-files.sha256
scripts/
  verify-snapshot.ps1
```

`source/` 保留上游的相对目录结构，便于与原仓库路径和源码链接互相映射。新增的 `source/vendor/README.md` 记录了精选 vendor 包的范围和用途。

## 精选范围

| 主题 | 主要路径 |
|---|---|
| Cordis 运行时 | `source/vendor/cordis` |
| 配置树与热更新 | `source/vendor/loader`、`include`、`group`、`hmr` |
| 配置 schema 与 Timer | `source/vendor/schemastery`、`timer` |
| Profile 与启动 | `source/packages/boot/app-boot` |
| Bundle 组合 | `source/packages/bundle/base`、`sdk-minimal` |
| Tool 与模型能力 | `source/packages/core/tools`、`tool-registry-native`、`tool-registry-ptc` |
| Session 与持久化 | `source/packages/core/session*`、`source/packages/session` |
| Agent 接口与循环 | `source/packages/core/agent`、`agent-loop` |
| LLM 流与重试 | `source/packages/llm` |
| 文件、Shell 与进程 | `source/packages/fs`、`shell`、`subprocess`、`terminal` |
| 隔离与策略 | `source/packages/sandbox` |
| 子 Agent | `source/packages/subagent` |
| 扩展能力 | `source/packages/mcp`、`skill`、`preset`、`extensions/tool-cordis` |
| 上下文管理 | `source/packages/compaction`、`attachment`、`token-meter` |

精选包保留原始 `src`、测试、README、locale 和包级配置。测试是学习行为契约的重要材料。七个 vendor 包与上游同一提交逐文件一致，共 59 个文件。

## 快照边界

本仓库是源码阅读与架构学习快照，不是上游官方仓库，也不包含完整构建环境。完整构建所需的根级 pnpm 工作区、未选包、产品 UI、桌面端、Web 客户端、发布流水线与生成目录未纳入范围。

需要运行完整项目时，请回到上游 monorepo 并检出同一提交。版本和恢复命令见 [UPSTREAM.md](UPSTREAM.md)。

## 来源校验

`metadata/source-files.sha256` 覆盖 `source/` 下的全部文件。可在仓库根目录运行以下命令。

```powershell
pwsh -File .\scripts\verify-snapshot.ps1
```

校验通过后会输出已核验文件数量。

## 许可

上游源码采用 MIT License。原始许可与第三方声明分别保存在 [LICENSE](LICENSE) 和 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。归属与改动说明见 [NOTICE.md](NOTICE.md)。