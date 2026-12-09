# 上游与版本记录

## 来源

- Repository: <https://github.com/deepseek-ai/deepseek-harness>
- Default branch at survey time: `master`
- Selected tag: `dsh-v0.2.3-alpha.4`
- Selected commit: `da0d9842537f4ce472691d53ad9467eaa5a0b0a8`
- Commit time: `2026-12-05T12:54:56Z`
- License: MIT
- Upstream archive: <https://github.com/deepseek-ai/deepseek-harness/archive/refs/tags/dsh-v0.2.3-alpha.4.tar.gz>

## 选择依据

该标签是调研日期 `2026-12-09` 可见的最新发行标签。版本包含完整的插件组合、Agent Loop、Session 事件日志、Native/PTC 工具、LLM adapter、Subagent、MCP、Skill、Compaction、Sandbox 和对应中文架构文档。

未选更早标签，原因是本仓库聚焦当前成熟结构的整体学习。版本历史可通过上游 tags 页面比较。

<https://github.com/deepseek-ai/deepseek-harness/tags>

## 快照处理

- 从准确标签对应的 GitHub tarball 提取源码。
- 保留精选包的上游相对路径。
- 保留包内源码、测试、README、locale 和包级配置。
- 保留选定的中文与英文架构文档。
- 新增 Cordis、Loader、Include、Group、HMR、Timer 与 Schemastery 七个 vendor 核心包。
- 新增中文插件架构研究文档、学习指南、来源元数据和哈希清单。
- 新增 `source/vendor/README.md` 说明精选包范围。
- 未修改精选源码的内容。

## 恢复完整工程

本仓库是精选快照。需要完整依赖安装与运行环境时，应克隆上游仓库并检出同一提交。

```powershell
git clone https://github.com/deepseek-ai/deepseek-harness.git
git -C deepseek-harness checkout da0d9842537f4ce472691d53ad9467eaa5a0b0a8
```

上游项目可能继续演进。学习本地快照时，请以本文件记录的提交为锚点。