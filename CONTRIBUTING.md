# Contributing

agent-workflows is a personal project; bug reports and fixes are welcome.

- **Bugs:** use the bug report form, naming the skill or command, the agent and its version, what happened and what you expected. Leave out secrets, auth files and session content.
- **Security problems:** report them privately, see [SECURITY.md](SECURITY.md).
- **Ideas and new skills:** open an issue first. The project stays small on purpose.

## Development

[AGENTS.md](AGENTS.md) holds the project rules, for agents and people alike. CI runs these checks, and they should pass before a pull request:

```sh
uv run pytest
uv run ruff format --check .
uv run ruff check .
```

`git config core.hooksPath hooks` turns on a pre-commit hook that runs `gitleaks` on staged changes. `scripts/smoke-install.sh` installs the public skills with the Skills CLI into temporary folders and compares them with the checkout (needs Node.js and network).

A pull request describes the problem, the change and the commands run with their results; for a skill, also the agents it was tried with. One change per pull request.
