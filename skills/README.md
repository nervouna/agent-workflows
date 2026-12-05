# Skill prerequisites

What each public skill needs. Installing a skill does not install these.

| Skill | Needs |
| --- | --- |
| [agent-guard](agent-guard/SKILL.md) | Python 3.9+ and Git; the simq skill for the `simq` rule. `bin/agent-guard install` previews, then writes, each agent's global hook config; Codex runs a new hook only after you trust it in `/hooks`. Pi connects through the bundled extension |
| [app-icon-design](app-icon-design/SKILL.md) | Image generation or existing artwork; macOS and Xcode 26+ for Icon Composer documents |
| [apple-signing-workflow](apple-signing-workflow/SKILL.md) | macOS and Xcode; your own Apple Developer account, certificates and profiles |
| [context-diet](context-diet/SKILL.md) | Python 3.9+ and Git. The ablation needs an agent CLI that runs fresh headless sessions (`references/runners.md`) and a second model to judge; one experiment is a dozen or more full agent sessions |
| [keep-calm-and-yolo-on](keep-calm-and-yolo-on/SKILL.md) | Git and an agent with implementer and reviewer subagents |
| [mcp-secrets-and-local-config](mcp-secrets-and-local-config/SKILL.md) | The target service's credentials; `op` for 1Password flows. Secret file paths follow Codex (`~/.codex/secrets`) |
| [node-npm-workflow](node-npm-workflow/SKILL.md) | macOS with mise-managed Node and npm |
| [orchestrate](orchestrate/SKILL.md) | Git, signed-in `gh`, and an agent that can dispatch isolated subagents (Claude Code, Codex, Antigravity or Pi); Python 3.9+ for `scripts/orch.py`, Node.js 22.19+ for the Pi extension |
| [project-memory](project-memory/SKILL.md) | An agent that can edit project files |
| [python-workflow](python-workflow/SKILL.md) | macOS with mise and uv |
| [repo-storefront](repo-storefront/SKILL.md) | Signed-in `gh` and Git. Screenshots need macOS (`swiftc` for `winlist`, Xcode simulators for iOS); terminal renders need Chrome and network; `frame-shot` and `contact-sheet` need uv; banners need image generation |
| [review-and-merge-branch](review-and-merge-branch/SKILL.md) | Git and independent reviewer subagents; written for Codex's native subagents and `codex review` |
| [simq](simq/SKILL.md) | macOS with Xcode command line tools and `/usr/bin/python3`; `jq` for the tests. Register the optional hook in Claude Code's `settings.json` yourself; other agents set `SIMQ_SESSION` per session |
