# Agent Workflows

- Never print secrets, session content, auth files or raw environment files.

## Public skills (`skills/`)

- Written for any agent that reads `SKILL.md`. When a skill relies on one agent's own features, say so in its prerequisites in `skills/README.md`.
- No private hosts or account names: make them parameters, or keep the skill out of this repository.
- Bundled scripts find their own folder even through a symlink, and keep runtime state under `${XDG_STATE_HOME:-~/.local/state}/<skill>`, never in the skill folder.
