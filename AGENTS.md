# Agent Workflows

- `~/.codex` is an external target: inspect it read-only by default, change it only deliberately, and never mirror its runtime state here.
- Never print secrets, session content, auth files or raw environment files.
- Don't commit generated reports that contain local paths, account identifiers or sensitive config values unless reviewed.
- Destructive maintenance commands need an explicit flag and a clear confirmation path.
- Prefer small CLI commands with explicit output and a non-zero exit code for failed checks.

## Public skills (`skills/`)

- Written for any agent that reads `SKILL.md`. When a skill relies on one agent's own features, say so in its prerequisites in `skills/README.md`.
- No private hosts or account names: make them parameters, or keep the skill out of this repository.
- Bundled scripts find their own folder even through a symlink, and keep runtime state under `${XDG_STATE_HOME:-~/.local/state}/<skill>`, never in the skill folder.
