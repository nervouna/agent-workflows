# agent-workflows

[English](README.md) | 简体中文

[![Release](https://img.shields.io/github/v/release/nervouna/agent-workflows)](https://github.com/nervouna/agent-workflows/releases/latest)
![Python 3.12+](https://img.shields.io/badge/python-3.12%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![Agent Workflows](docs/images/banner.jpg)

适用于 Claude Code、Codex 等 AI 编码 agent 的工作流技能，另附一个只读命令，审计本地 Codex 配置目录（`~/.codex`）。技能是写在 `SKILL.md` 里的指引，有的附带辅助脚本。

这是个人项目：作者自己在用的工作流，公开出来供他人按需安装。部分技能以 macOS、mise、uv 或 Xcode 为前提，各技能的使用前提见[技能目录](skills/README.md)。

## 技能

| 技能 | 用途 |
| --- | --- |
| [agent-guard](skills/agent-guard/SKILL.md) | Claude Code、Codex、Antigravity 和 Pi 共用的命令前置 hook，拒绝会留下磁盘垃圾的命令（每个 worktree 一份 DerivedData、新建模拟器、配置文件备份、不经队列的模拟器测试） |
| [app-icon-design](skills/app-icon-design/SKILL.md) | 设计应用图标，制作 Apple Icon Composer 文档（`.icon`） |
| [apple-signing-workflow](skills/apple-signing-workflow/SKILL.md) | 按预期团队构建、签名并验证 Apple 平台应用 |
| [context-diet](skills/context-diet/SKILL.md) | 把能机械检查的 agent 指令转成测试和 lint 规则，剩下的文本只有在盲测消融证明有用时才保留 |
| [keep-calm-and-yolo-on](skills/keep-calm-and-yolo-on/SKILL.md) | 带审查、逐个任务实施复杂功能 |
| [mcp-secrets-and-local-config](skills/mcp-secrets-and-local-config/SKILL.md) | 配置 MCP、API key 和 `.env`，不暴露凭据 |
| [node-npm-workflow](skills/node-npm-workflow/SKILL.md) | macOS 上用 mise 管理的 Node 和 npm |
| [orchestrate](skills/orchestrate/SKILL.md) | 通过 GitHub issue 和 PR 推进项目，每个 issue 派一个隔离的实现 agent |
| [project-memory](skills/project-memory/SKILL.md) | 在 `.codex/project-memory.md` 里保存长期项目决策 |
| [python-workflow](skills/python-workflow/SKILL.md) | macOS 上用 uv 和 mise 的 Python |
| [repo-storefront](skills/repo-storefront/SKILL.md) | 让公开 GitHub 仓库对访客友好：README 开头、社区文件、截图、仓库设置 |
| [review-and-merge-branch](skills/review-and-merge-branch/SKILL.md) | 多轮独立审查本地分支，得到 GO 结论后在本地合并 |
| [simq](skills/simq/SKILL.md) | Mac 上全机共用的 iOS 模拟器测试队列 |

## 安装

需要 Node.js（含 `npx`）和 Git。安装前先读对应技能的 `SKILL.md`。

```sh
npx skills add nervouna/agent-workflows --list
npx skills add nervouna/agent-workflows --skill <name> -a claude-code -a codex -g
```

`-g` 为当前用户安装，去掉则装到当前项目。`--skill '*'` 安装全部公开技能。其他选项见 [Skills CLI](https://github.com/vercel-labs/skills)。

## Codex 配置审计

检查 `~/.codex` 是否是带有防止提交 secrets 措施的 Git 仓库。只读，需要 Python 3.12+ 和 uv，有检查不通过时以 1 退出。

```sh
uv run python -m codex_maintenance audit [--codex-home <path>] [--json]
```

## 参与

见 [CONTRIBUTING.md](CONTRIBUTING.md)，安全问题见 [SECURITY.md](SECURITY.md)。仓库采用 [MIT 许可证](LICENSE)，每个公开技能都附带一份。
