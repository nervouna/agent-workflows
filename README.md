# agent-workflows

English | [简体中文](README.zh-CN.md)

[![Release](https://img.shields.io/github/v/release/nervouna/agent-workflows)](https://github.com/nervouna/agent-workflows/releases/latest)
![Python 3.12+](https://img.shields.io/badge/python-3.12%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![Agent Workflows](docs/images/banner.jpg)

Reusable workflow skills for AI coding agents such as Claude Code and Codex, installed with the [Vercel Skills CLI](https://github.com/vercel-labs/skills), and a read-only command that audits a local Codex home (`~/.codex`). A skill is a `SKILL.md` file of instructions, sometimes with helper scripts; it does not install tools or grant an agent new capabilities.

## Status

This is a personal project: the workflows its author uses with Claude Code and Codex, published so others can install the ones that fit. Several skills assume the author's environment (macOS, mise, uv, Xcode), and some still rely on one agent's own features; the [skill catalog](skills/README.md) lists each skill's prerequisites. Installing skills needs Node.js, npm (with `npx`), Git and an agent that supports skills; the audit tool needs Python 3.12 or later and `uv`. No API key or account is needed to install anything here. The documentation is in Chinese and English; the skills themselves are in English.

Releases are source only. Skills install straight from the repository's `main` branch, and the audit tool runs from a checkout.

## How it is built

The repository's `AGENTS.md` holds the rules coding agents follow here: treat `~/.codex` as an external target that is inspected read-only by default, never print secrets, session content or auth files, require an explicit flag and a confirmation path for anything destructive, use `uv`, keep code in `src/codex_maintenance/` and tests in `tests/`, and run formatting, linting and tests before calling work done. See [CONTRIBUTING.md](CONTRIBUTING.md) to report a bug or send a fix, and [SECURITY.md](SECURITY.md) for security problems.

## Skills

| Skill | What it does |
| --- | --- |
| [agent-guard](skills/agent-guard/SKILL.md) | One pre-command guard for Claude Code, Codex, Antigravity and Pi hooks: refuses xcodebuild in a worktree without `-derivedDataPath`, `simctl create`, backup copies of config files and simulator tests outside simq, and says what to run instead; starts in observe mode |
| [app-icon-design](skills/app-icon-design/SKILL.md) | Designs and prepares app icons, and makes, renders and wires up Apple's Icon Composer documents (`.icon`) for macOS and iOS |
| [apple-signing-workflow](skills/apple-signing-workflow/SKILL.md) | Builds, packages and diagnoses signing for Apple platform apps: automatic signing, team, certificates, provisioning profiles, entitlements |
| [context-diet](skills/context-diet/SKILL.md) | Audits a repository's agent instructions, skills and docs, moves what a machine can check into lint rules, types and tests, then runs a pre-registered blind ablation of the remaining text and deletes what fails |
| [keep-calm-and-yolo-on](skills/keep-calm-and-yolo-on/SKILL.md) | Runs reviewed development of a complex feature: scoped requirements, planning, serial implementation, P0/P1 review, local task commits and final acceptance |
| [mcp-secrets-and-local-config](skills/mcp-secrets-and-local-config/SKILL.md) | Sets up MCP servers, API keys, `.env` files and 1Password `op` flows without exposing credentials |
| [node-npm-workflow](skills/node-npm-workflow/SKILL.md) | Handles Node, npm, npx, package manager choice, Corepack and mise-managed Node paths on macOS |
| [orchestrate](skills/orchestrate/SKILL.md) | Runs a project as orchestrator through GitHub: issues as specs, one isolated implementer agent and one PR per issue, review by re-running the acceptance commands, then merge and release. Adapters for Claude Code, Codex, Antigravity and Pi |
| [project-memory](skills/project-memory/SKILL.md) | Keeps durable project constraints and decisions in `.codex/project-memory.md`, so they travel with the repository |
| [python-workflow](skills/python-workflow/SKILL.md) | Handles Python interpreters, dependencies and tests with uv and mise on macOS |
| [repo-storefront](skills/repo-storefront/SKILL.md) | Makes public GitHub repositories presentable to visitors: audits community files and settings, then on approval rewrites the README top, adds SECURITY.md, CONTRIBUTING.md and issue forms, takes and frames screenshots, and delivers one PR per repository |
| [review-and-merge-branch](skills/review-and-merge-branch/SKILL.md) | Reviews a committed local branch in independent rounds, fixes P0/P1 blockers, and merges it locally after a GO verdict; it does not push unless asked |
| [simq](skills/simq/SKILL.md) | Queues iOS simulator test runs machine-wide on a Mac (two at a time by default), boots and shuts down each run's device, and offers an optional Claude Code hook that refuses unqueued simulator tests |

Read a skill's `SKILL.md` before installing it, to check that its permissions and environment fit yours. The [catalog](skills/README.md) lists each skill's prerequisites.

## Install skills

Install one skill for the current user, for Claude Code, Codex or both:

```sh
npx skills add nervouna/agent-workflows --skill app-icon-design -a claude-code -g
npx skills add nervouna/agent-workflows --skill app-icon-design -a codex -g
npx skills add nervouna/agent-workflows --skill app-icon-design -a claude-code -a codex -g
```

Other forms:

```sh
# List the skills, or choose interactively for the current project
npx skills add nervouna/agent-workflows --list
npx skills add nervouna/agent-workflows -a claude-code -a codex

# Install every public skill into the current project
npx skills add nervouna/agent-workflows --skill '*' -a claude-code -a codex
```

Where the files go:

| Agent | Project install | Global install (`-g`) |
| --- | --- | --- |
| Claude Code (`-a claude-code`) | `.claude/skills/` | `$CLAUDE_CONFIG_DIR/skills/`, by default `~/.claude/skills/` |
| Codex (`-a codex`) | `.agents/skills/` | `~/.agents/skills/` |

With both agents, the CLI keeps one copy in the `.agents/skills/` directory and links Claude Code's entry to it. A project install also writes a `skills-lock.json` to the project root. Quote `'*'` so the shell does not expand it. Check for skills with the same name and for your own edits before installing, then confirm in a new agent session that the skill is available. With a local clone, you can pass the clone's absolute path instead of `nervouna/agent-workflows`. Run `npm view skills engines` for the CLI's Node.js requirement.

The repository also has an internal skill in `.agents/skills/` for its own maintenance. It is not part of the public catalog; `metadata.internal: true` only hides it from default discovery. To install the public skills in bulk, use `--skill '*'`, not `--all`.

## Codex home audit

`codex-maintenance audit` checks that a Codex home is kept as a Git repository with guards against committing secrets. It is read-only: it runs `git` commands and reads `.gitignore`, and does not read or print secrets, sessions or history. It does not replace `~/.codex` or store any Codex state.

```sh
uv run python -m codex_maintenance audit
uv run python -m codex_maintenance audit --codex-home <path> --json
```

The checks are: the directory exists, it is a Git repository, `core.hooksPath` is `hooks`, `hooks/pre-commit` and `.gitleaks.toml` exist, `.gitignore` starts with `*` followed by whitelist exceptions, and none of `auth.json`, `history.jsonl`, `sessions`, `shell_snapshots` or `secrets` is tracked. Output looks like this:

```text
Codex home: /Users/<you>/.codex
Status: pass
- pass: codex-home-exists (directory exists)
- pass: git-repository (git repository detected)
- pass: tracked-hooks-path (core.hooksPath=hooks)
...
```

The command exits with 1 if any check fails. See the [audit runbook](docs/runbooks/codex-home-audit.md). The Python package, module and command keep the names `codex-maintenance`, `codex_maintenance` and `codex-maintenance`.

## Development

```sh
uv run pytest
uv run ruff format --check .
uv run ruff check .
git diff --check
```

The tests check skill names, frontmatter, catalog links, self-contained skill directories and the bundled licenses, plus the audit command. `hooks/pre-commit` runs `gitleaks protect --staged --redact` and needs `gitleaks` installed. The [skill distribution runbook](docs/runbooks/skill-distribution.md) describes an isolated installation check.

## License

The repository is under the [MIT license](LICENSE), and each public skill carries the same license text.
