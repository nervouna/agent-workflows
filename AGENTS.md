# Agent Workflows Workspace

## Scope

- This repository stores reusable agent skills for Claude Code, Codex and other agents that read `SKILL.md`, plus Codex maintenance tools, tests, runbooks, and templates.
- Do not mirror runtime state from `~/.codex`.
- Treat `~/.codex` as an external target that tools inspect or update deliberately.

## Safety

- Default to read-only inspections for `~/.codex`.
- Never print secrets, session content, auth files, or raw environment files.
- Do not commit generated reports that contain local paths, account identifiers, or sensitive config values unless reviewed.
- Destructive maintenance commands must require an explicit flag and a clear confirmation path.

## Development

- Use `uv` for Python commands.
- Keep production code in `src/codex_maintenance/`.
- Keep tests in `tests/`.
- Run formatting, linting, tests and `git diff --check` before declaring code work complete.
- Public skills follow the skill rules in `CONTRIBUTING.md`: self-contained, agent-neutral, no private hosts or personal paths, bash 3.2 scripts.
- Prefer small CLI commands with explicit output and non-zero exit codes for failed checks.
