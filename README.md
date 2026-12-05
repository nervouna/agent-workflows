# agent-workflows

English | [简体中文](README.zh-CN.md)

[![Release](https://img.shields.io/github/v/release/nervouna/agent-workflows)](https://github.com/nervouna/agent-workflows/releases/latest)
![Python 3.12+](https://img.shields.io/badge/python-3.12%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![Agent Workflows](docs/images/banner.jpg)

Workflow skills for AI coding agents such as Claude Code and Codex, and a read-only audit command for a local Codex home (`~/.codex`). A skill is a `SKILL.md` file of instructions, sometimes with helper scripts.

This is a personal project: the workflows its author uses, published so others can install the ones that fit. Several skills assume macOS, mise, uv or Xcode; the [catalog](skills/README.md) lists each skill's prerequisites.

## Skills

| Skill | What it does |
| --- | --- |
| [agent-guard](skills/agent-guard/SKILL.md) | A pre-command hook for Claude Code, Codex, Antigravity and Pi that refuses commands leaving disk clutter behind (per-worktree DerivedData, new simulators, config backups, unqueued simulator tests) |
| [app-icon-design](skills/app-icon-design/SKILL.md) | Designs app icons and builds Apple Icon Composer documents (`.icon`) |
| [apple-signing-workflow](skills/apple-signing-workflow/SKILL.md) | Builds, signs and verifies Apple platform apps against the intended team |
| [context-diet](skills/context-diet/SKILL.md) | Turns checkable agent instructions into tests and lint rules, and keeps the remaining text only if a blind ablation shows it helps |
| [keep-calm-and-yolo-on](skills/keep-calm-and-yolo-on/SKILL.md) | Reviewed, task-by-task implementation of a complex feature |
| [mcp-secrets-and-local-config](skills/mcp-secrets-and-local-config/SKILL.md) | Sets up MCP servers, API keys and `.env` files without exposing credentials |
| [node-npm-workflow](skills/node-npm-workflow/SKILL.md) | Node and npm with mise on macOS |
| [orchestrate](skills/orchestrate/SKILL.md) | Runs a project through GitHub issues and pull requests, one isolated implementer agent per issue |
| [project-memory](skills/project-memory/SKILL.md) | Keeps durable project decisions in `.codex/project-memory.md` |
| [python-workflow](skills/python-workflow/SKILL.md) | Python with uv and mise on macOS |
| [repo-storefront](skills/repo-storefront/SKILL.md) | Makes public GitHub repositories presentable: README top, community files, screenshots, settings |
| [review-and-merge-branch](skills/review-and-merge-branch/SKILL.md) | Reviews a local branch in independent rounds and merges it locally after a GO verdict |
| [simq](skills/simq/SKILL.md) | A machine-wide queue for iOS simulator test runs on a Mac |

## Install

Needs Node.js with `npx`, and Git. Read a skill's `SKILL.md` before installing it.

```sh
npx skills add nervouna/agent-workflows --list
npx skills add nervouna/agent-workflows --skill <name> -a claude-code -a codex -g
```

`-g` installs for the current user; leave it out to install into the current project. `--skill '*'` installs every public skill. The [Skills CLI](https://github.com/vercel-labs/skills) documents the other options.

## Codex home audit

Checks that `~/.codex` is a Git repository with guards against committing secrets. It is read-only, needs Python 3.12+ and uv, and exits with 1 if a check fails.

```sh
uv run python -m codex_maintenance audit [--codex-home <path>] [--json]
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) for security problems. The repository is under the [MIT license](LICENSE); each public skill carries a copy.
