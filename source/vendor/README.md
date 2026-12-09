# 精选 vendor 源码

本目录保留 DeepSeek Harness 在提交 `da0d9842537f4ce472691d53ad9467eaa5a0b0a8` 中使用的七个核心 vendor 包。复制范围包括 `src`、README、LICENSE、`package.json`、TypeScript 配置、locale 与入口脚本。

| 包 | 研究重点 |
|---|---|
| `cordis` | Context 代理、Fiber 生命周期、Service 注册、类型化事件、隔离和 effect 清理 |
| `loader` | entry tree、模块导入、配置更新、运行时 isolate realm 与持久化接口 |
| `include` | YAML/JSON entry 文件、Patch 组合、journal、冲突合并与原子回写 |
| `group` | 把嵌套 entry 列表挂成独立生命周期单元 |
| `hmr` | 追踪模块依赖，按受影响插件 entry 做局部热重载 |
| `timer` | 把 timeout、interval、debounce 和 throttle 绑定到 Fiber |
| `schemastery` | 配置 schema、默认值、校验、UI 元数据与 volatile 标记 |

这些源码与上游相同路径逐文件一致。精选版本用于固定学习锚点，不替代已发布的 npm 包。理解机制时请从 [PLUGIN_ARCHITECTURE.md](../../PLUGIN_ARCHITECTURE.md) 开始。