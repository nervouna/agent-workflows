# Claude Code Adapter

Use this reference when running `orchestrate` inside Claude Code.

## Project conventions

- Project documentation and standing grants live in `CLAUDE.md` (or `AGENTS.md` when the repo uses it) and project memory.
- If the repository also uses `delegate` for external workers (Codex, Gemini, GLM, image generation, cross-family second opinions), route external workers through `delegate` rather than improvising raw CLI calls here.

## Model mapping

Claude Code's `Agent` tool accepts stable family aliases rather than dated snapshot IDs:

| Tier | `Agent` `model` | Use for |
|---|---|---|
| Fast (default) | `haiku` | Well-specified work, single-subsystem features, tests, docs, moderate desktop work |
| Strong | `sonnet` | Cross-subsystem work, heavy live desktop driving, tricky concurrency, or ambiguous specs |
| External workers | Via a worker-dispatch skill such as `delegate`, if installed | Image generation or a cross-family read-only second opinion on a high-risk PR |

The orchestrator session typically runs on `opus`.

## Dispatch

- Fill [../templates/brief.md](../templates/brief.md) and pass it as the `Agent` prompt with `model` and `isolation: "worktree"`.
- Run implementers in the background. Pass `run_in_background: true` only if the `Agent` tool's parameter list has it: the desktop app's `Agent` tool has no such parameter, rejects unknown ones, and already runs subagents in the background. Either way, end the turn or continue independent work; the result arrives as a notification.
- **PR gates**: run `python3 <skill-dir>/scripts/orch.py gates --pr N --wait 900` with the Bash tool's `run_in_background` and end the turn; its completion notice arrives when the gates settle or the wait ends.
- If the project uses a machine-wide queue (such as `simq` for iOS simulators), include the exact queue wrapper command under `Environment facts` in the brief.
- Never perform an action an implementer was refused by a safety or permission check (screenshots, input events, permission changes); surface it to the user.

## Rework, merge, and metrics

- **Rework**: resume with `SendMessage` to the subagent's agent ID if its context is still small; otherwise dispatch a fresh `Agent` with the defect brief and the PR branch.
- **Metrics**: take the implementer's resolved model, total tokens, and tool calls from the usage the `Agent` result reports, add them up across rework rounds, and pass them to `orch.py delivery-record --model … --tokens … --tool-calls …`. `scripts/usage.py` does not read Claude Code transcripts.
- **Merge and cleanup**: `orch.py merge --pr N --sha <accepted head>`. Claude Code manages worktrees created by `isolation: "worktree"`; check for stray processes with `orch.py leftovers --path <worktree>` and delete a leftover local branch with `orch.py cleanup --branch <N>-<slug>`.
