# 技能目录

下表是本仓库的公开技能。它们是工作流指引，不是运行时或工具的安装包；安装前应阅读对应 `SKILL.md`，确认权限和环境适用。技能面向所有读取 `SKILL.md` 的 agent，依赖某个 agent 专有功能的，在使用前提里注明。

| 技能 | 用途 | 使用前提 |
| --- | --- | --- |
| [agent-guard](agent-guard/SKILL.md) | Claude Code、Codex、Antigravity 和 Pi 共用的命令前置检查：拒绝 worktree 里不带 `-derivedDataPath` 的 xcodebuild、`simctl create`、配置文件的备份副本和不经 simq 的模拟器测试，每次拒绝都给出替代命令；默认观察模式，只记录不拦截 | Python 3.9+、Git；`simq` 规则需要同时安装 simq 技能；`bin/agent-guard install` 预览并写入三个 agent 的全局 hook 配置，写入前须征得用户同意；Codex 的新 hook 要用户在 `/hooks` 里信任后才运行；Pi 通过技能自带的扩展接入 |
| [app-icon-design](app-icon-design/SKILL.md) | 探索、制作和集成应用图标，包括编写、渲染和接入 Icon Composer 文档（`.icon`） | 图片生成能力或现有素材；Apple 图标流程需要 macOS 和 Xcode 26 以上（`bin/icon-render` 用 Xcode 自带的 `ictool` 和 `actool`）；Icon Composer 应用和 GUI 自动操作是可选的 |
| [apple-signing-workflow](apple-signing-workflow/SKILL.md) | 检查 Apple 构建、签名、描述文件及成品身份 | macOS、对应 Xcode 工具；实际签名需要用户自己的账号、证书和适用描述文件，团队从项目和用户要求确定 |
| [context-diet](context-diet/SKILL.md) | 审计面向 agent 的指令、技能和文档，把能机械检查的要求转成 lint、类型和测试，再对剩余文本做预先登记的盲测消融，删掉没通过规则的部分 | Git、Python 3.9+；消融需要能无头运行全新会话的 agent CLI（`references/runners.md` 有 Claude Code 和 Codex 的写法，Codex 隔离用户级指令要另设 `HOME`/`CODEX_HOME`），以及另一个模型做评审；每组实验是十几次完整 agent 会话，开跑前须征得用户同意 |
| [keep-calm-and-yolo-on](keep-calm-and-yolo-on/SKILL.md) | 明确当前交付和停止条件，按范围选择轻量路径或复杂功能实施流程 | 复杂实施需实现与独立审查子代理、Git 和适用测试工具；目录骨架无需完整流程，安装技能不会新增子代理能力 |
| [mcp-secrets-and-local-config](mcp-secrets-and-local-config/SKILL.md) | 安全配置 MCP、环境文件与本地凭据 | 目标服务及其凭据；使用 1Password 流程时另需 `op`，本技能不提供任何密钥；MCP 密钥文件的路径按 Codex（`~/.codex/secrets`）写 |
| [node-npm-workflow](node-npm-workflow/SKILL.md) | 统一 Node/npm 工具链与验证方式 | 面向 macOS、mise 管理 Node、npm 的环境；尊重项目已有包管理器配置 |
| [orchestrate](orchestrate/SKILL.md) | 以编排者身份通过 GitHub 推进项目：issue 即规格，每个 issue 派一个隔离的实现 agent 开一个 PR，复跑验收命令审查后合并发布 | Git、已登录的 `gh`、能派发隔离子代理的 agent（Claude Code、Codex、Antigravity、Pi 各有适配说明）；`scripts/orch.py` 需要 Python 3.9+，Pi 扩展需要 Node.js 22.19+；合并、发版等按用户授予的常设权限执行 |
| [project-memory](project-memory/SKILL.md) | 维护可随仓库流转的长期项目约束与决策 | 可读写项目文件的 agent；新建或维护记忆须有用户或项目规则授权；记忆文件固定为 `.codex/project-memory.md` |
| [python-workflow](python-workflow/SKILL.md) | 统一 Python 解释器、依赖和测试流程 | 面向 macOS、mise 与 uv 的环境；具体 Python 版本及检查由项目决定 |
| [repo-storefront](repo-storefront/SKILL.md) | 让公开 GitHub 仓库对陌生访客友好：审计社区文件和设置，经同意后重写 README 开头，补 SECURITY.md、CONTRIBUTING.md 和 issue 表单，截图并加背景，每个仓库交付一个 PR | 已登录的 `gh` 和 Git；截图需要 macOS（`winlist` 要 `swiftc`，iOS 截图要 Xcode 模拟器），终端渲染需要 Chrome 和网络，`frame-shot`、`contact-sheet` 需要 `uv`；生成横幅需要另有生图能力；推送、改设置、合并和发版都要逐项征得用户同意 |
| [review-and-merge-branch](review-and-merge-branch/SKILL.md) | 独立审查已提交分支，并通过门禁后本地合并 | Git、独立审查子代理、项目检查工具和明确的本地合并授权；不隐含远端操作授权；按 Codex 的原生子代理和 `codex review` 编写 |
| [simq](simq/SKILL.md) | Mac 上全机共用的 iOS 模拟器测试队列：默认同时最多两个，替每次运行启动并关闭模拟器，可选的 Claude Code hook 会拒绝不经队列的模拟器测试 | 只能在 macOS 上用：Xcode 命令行工具和 `/usr/bin/python3`；测试脚本需要 `jq`；hook 需要在 Claude Code 的 `settings.json` 里自行注册，其他 agent 用 `SIMQ_SESSION` 区分会话 |

## 安装

需要 Node.js、npm（包含 `npx`）、Git，以及支持技能的 agent。通过 `npm view skills engines` 查看 CLI 的 Node 版本要求。用 `-a` 指定目标 agent：`-a claude-code` 装给 Claude Code，`-a codex` 装给 Codex，两个都写就同时装。技能能否完整执行，取决于 agent 自己的工具能力（子代理、GUI 操作、网络等）。

以下命令以远端已经作为公开的 `nervouna/agent-workflows` 发布为前提：

```sh
# 列出技能，或交互选择安装到当前项目
npx skills add nervouna/agent-workflows --list
npx skills add nervouna/agent-workflows -a claude-code -a codex

# 安装单个技能到当前项目
npx skills add nervouna/agent-workflows --skill app-icon-design -a claude-code
npx skills add nervouna/agent-workflows --skill app-icon-design -a codex

# 安装全部公开技能到当前项目，同时装给两个 agent
npx skills add nervouna/agent-workflows --skill '*' -a claude-code -a codex

# 加 -g 可为当前用户全局安装
npx skills add nervouna/agent-workflows --skill '*' -a claude-code -a codex -g
```

安装位置：

| Agent | 项目安装 | 全局安装（`-g`） |
| --- | --- | --- |
| Claude Code（`-a claude-code`） | `.claude/skills/` | `$CLAUDE_CONFIG_DIR/skills/`，默认 `~/.claude/skills/` |
| Codex（`-a codex`） | `.agents/skills/` | `~/.agents/skills/` |

同时装给两个 agent 时，CLI 只在 `.agents/skills/` 这一层保留一份，Claude Code 的条目链接到它；项目安装还会在项目根目录写入 `skills-lock.json`。使用引号保护 `'*'`，避免 shell 将它展开为本地文件名。安装前检查同名技能和自己的修改；确认安装结果后，在新的 agent 任务中验证所需技能可以使用。

已有本地克隆时，也可把命令中的 `nervouna/agent-workflows` 换成克隆目录的绝对路径。更换电脑只需安装所选技能和其运行前提，不需要复制作者的 agent 配置、凭据或运行状态，也不需要本仓库的 Python 开发依赖。

## 内部技能与许可

仓库维护技能位于 `.agents/skills/`，不是上表公开目录的一部分。`metadata.internal: true` 只用于默认发现过滤，不保密，也不阻止显式安装或通过 `INSTALL_INTERNAL_SKILLS=1` 发现它。批量公开安装使用 `--skill '*'`，不要改为可能包含额外目标的 `--all`。

整个仓库采用 [MIT 许可证](../LICENSE)，每个公开技能目录内均包含同样的 `LICENSE`，按项安装也会携带许可文本。

维护者可使用[原生安装与公开验证手册](../docs/runbooks/skill-distribution.md)复现隔离安装检查。CLI 的完整选项见 [Vercel Skills](https://github.com/vercel-labs/skills)。
