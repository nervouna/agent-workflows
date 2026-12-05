---
name: maintain-codex-agents
description: Use when editing ~/.codex/AGENTS.md from the agent-workflows repository, deciding whether user-level Codex guidance belongs in AGENTS.md or a reusable skill, compressing global instructions, or installing and updating this repository's skills for the maintainer's own agents with npx skills (Codex through ~/.agents/skills, Claude Code through its config directory's skills folder).
metadata:
  internal: true
---

# Maintain Codex Agents

## Core Principle

Keep `~/.codex/AGENTS.md` as a compact always-on instruction index. Put durable global rules there only when they must affect nearly every Codex task; move task-specific workflows into skills.

Keep public skills self-contained. Remove redundant general advice without dropping essential standalone constraints or making public skills depend on private user-level instruction files.

## Initial Inspection

1. Read `~/.codex/AGENTS.md` and find any existing content for the requested topic.
2. Run `wc -w ~/.codex/AGENTS.md`.
3. Inspect `git -C ~/.codex status --short` and `git -C ~/.codex diff -- AGENTS.md`; ignore unrelated `~/.codex` changes unless the task requires them.
4. Search this repository's `skills/` and `.agents/skills/` for an existing skill that already owns the topic.
5. For instruction audits, read relevant skills' descriptions, bodies and `agents/openai.yaml` defaults. Compare scope, authorization, output and stopping rules with applicable AGENTS instructions and available runtime capabilities. Inspect all custom skills only when requested or when evidence warrants it.

## Decision Gates

Keep content in `~/.codex/AGENTS.md` when it is:

- language, communication, or style guidance that should apply everywhere
- hard safety or verification rules
- universal Git or workflow constraints
- a one-line reference to a skill, such as `Use $python-workflow ...`

Extract or update a skill when the topic:

- exceeds about 60-80 words in `AGENTS.md`
- needs three or more steps, commands, exceptions, or examples
- applies only to a specific toolchain, product area, security setup, or maintenance workflow
- would push `AGENTS.md` above about 400 words
- is useful enough to reuse, but not universal enough to load every turn

Treat `<= 350` words as healthy, `351-399` as warning range, and `>= 400` as a hard prompt to compress or extract unless the new content is a global hard rule.

## Skill Placement

- Repository-level maintenance workflows belong in `$REPO_ROOT/.agents/skills/<skill-name>`.
- User-level reusable skills maintained by this repository belong in `$REPO_ROOT/skills/<skill-name>`.
- On the maintainer's own machines, install them like anyone else, from the public repository: `npx skills add nervouna/agent-workflows --skill <skill-name> -g -a claude-code -a codex`. The CLI keeps one copy in `~/.agents/skills/<skill-name>`, which Codex reads, and links `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/<skill-name>"` to it for Claude Code (quote it: on macOS the path contains a space).
- A change reaches those machines only after it is merged to `main` and `npx skills update -g --source nervouna/agent-workflows` runs. Do not edit an installed copy: the next update overwrites it.
- Before installing, find out what already sits at both targets: this repository's own install (listed with `"source": "nervouna/agent-workflows"` in `${XDG_STATE_HOME:-~/.local/state}/skills/.skill-lock.json`), another source's install, a symlink into a checkout, or a hand-made directory. List the planned changes and ask before replacing anything that is not this repository's own install; back up what you replace, and remove a symlink into a checkout first, so that the CLI does not write through it.
- Do not deploy repository-only maintenance skills into user-level skill directories.
- Avoid `~/.codex/skills` for new user skills; current Codex discovery uses `~/.agents/skills`.
- Leave `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/synced/"` alone; claude.ai sync manages it.

## Extraction Workflow

1. Create or update the skill source under this repository.
2. Replace detailed `~/.codex/AGENTS.md` content with a short `$skill-name` reference.
3. For user-level skills, once the change is merged to `main`, install or update each agent's copy from this repository, as described under Skill Placement.
4. Remove stale duplicate `~/.codex/skills/<skill-name>` entries only after confirming they are symlinks for the same skill, not real directories or unrelated files.
5. Keep `~/.codex` as an external target; do not broaden its Git whitelist or touch runtime state unless explicitly requested.

## Verification

Run the relevant checks before declaring completion:

- `quick_validate.py <skill-dir>` for each changed skill
- For user-level skill installs, the lock file entry's source, `readlink "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/<skill-name>"` (it should lead to `~/.agents/skills/<skill-name>`), and `diff -r` of `~/.agents/skills/<skill-name>` against `skills/<skill-name>` at `origin/main`
- `wc -w ~/.codex/AGENTS.md`
- `git diff --check`, and `git diff --cached --check` when changes are staged
- `git status --short --untracked-files=all`
- For changed routing, authorization, output or stopping rules, review representative task scenarios. Cover relevant boundaries such as advice-only requests, existing authorization, structured reviewer output or recurring blockers. Distinguish static analysis from executed workflows; metadata validation and word counts alone do not prove correct behavior.

For commits in this repository, keep staged changes scoped and run the required pre-commit review gate.
