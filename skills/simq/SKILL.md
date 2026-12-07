---
name: simq
description: Machine-wide queue for iOS simulator test runs on a Mac shared by several agent sessions. `simq run` waits for one of 2 slots, boots the device, runs the command under a time limit, then shuts the device down; `simq status` shows who holds the slots and who is waiting. Use when a command boots a simulator or runs `xcodebuild test` / `test-without-building` (XCUITest, UI tests, unit tests on a simulator), when the simq hook refuses a command, when writing a script that runs simulator tests, or when the user asks 模拟器排队、谁占着模拟器、simq status、跑 UI 测试/模拟器测试. macOS only. Not for `xcodebuild build`, `build-for-testing` or `swift test`, which do not need a simulator slot.
---

# simq: one queue for simulator test runs

Each booted simulator with a test run on it costs a lot of CPU, and several agent sessions testing at once once pushed a Mac's load average past 700 and made `xcodebuild` hang. simq caps the machine at 2 test runs at once; the rest wait, and sessions take turns (Details).

Command: `bin/simq` in the folder of this file, called by its full path in double quotes, since the path may contain spaces (written as `simq` below). It needs only macOS's `/usr/bin/python3`.

## Run tests

```
simq run --device <udid|name> [--time-limit <duration>] -- <command...>
```

1. Waits for a free slot, printing a status line every minute with the holders (pid, device, cwd, command).
2. Boots the device and waits until it is up (`simctl bootstatus -b`), for at most 5 minutes (Details).
3. Runs the command with `$SIMQ_DEVICE` (the UDID) and `$SIMQ_SLOT` set, in a process group of its own. If the command is still running at its time limit, simq stops it (Time limit).
4. Stops whatever the command left running in that group, shuts the device down, releases the slot, and exits with the command's status. It does this also after SIGINT, SIGTERM or SIGHUP, and after a failed boot.

```
simq run --device "$UDID" -- xcodebuild test -scheme Alfred -destination "id=$UDID"
```

- Start it in the background (in Claude Code, the Bash tool's `run_in_background: true`) and wait for the completion notice. The wait in the queue can exceed a tool's time limit; do not poll.
- Pick one existing simulator for the session (`xcrun simctl list devices available`) and pass the same one to every run; if the machine keeps a list of simulators for agents (as agent-guard does), take one from it. Don't create simulators: a new one takes about 30 s to boot instead of 3–4 s, its first-boot setup (wallpapers, widgets, Spotlight) loads the whole machine for minutes, the test included, and it stays on disk afterwards. A second run on a device another slot holds is refused.
- Do not boot the device yourself, and leave out `simctl boot` and `bootstatus -b`. A device that was already booted is used as is and left booted, because simq shuts down only what it booted.
- Point xcodebuild at the same device with `-destination id=<udid>`. Parallel testing (`-parallel-testing-enabled YES`, or a test plan that runs in parallel) boots clones of the device that the queue does not count; turn it off unless the project says otherwise.
- Wrap the whole sequence when it needs the device more than once: `simq run --device X -- bash -c 'xcodebuild build-for-testing … && xcodebuild test-without-building …'`. A `simq run` inside another one for the same device runs directly instead of queueing again; one for a different device is refused, because it would wait on the slot its parent holds.
- Scripts that run simulator tests call `simq run` themselves, or are run inside one as a whole.

Exit status: the command's own; 124 when the command ran past its time limit; 128+N when simq was stopped by signal N before the command finished; 127 or 126 when the command is missing or not executable; 125 for simq's own errors (bad usage, a bad time limit, unknown device, device in use, a boot that failed or did not finish within 5 minutes, `simctl list` not answering within 60 s).

## Time limit

A hung test run would otherwise hold its slot, and keep everyone waiting on it asleep, without end. So every command gets a time limit, counted from the command's start; the time spent queued and booting does not count.

- The limit is `--time-limit` (before `--`), else `$SIMQ_TIME_LIMIT`, else 90 minutes. A duration is a number with `s`, `m` or `h` (`45m`, `2h`, `1h30m`); a bare number is seconds. simq refuses a value it cannot read with exit 125, before queuing.
- `0` turns the limit off. Use it only for a run you watch yourself.
- When the limit passes, simq says so on stderr with the limit and the command, sends SIGTERM to the command's process group, and SIGKILL 30 s later if it is still running. Then it cleans up as after any run: what the command left running is stopped, the device is shut down, the slot is released, and simq exits 124, as `timeout(1)` does. The last line of its output says why.
- Set the limit above the run's longest normal duration, since a run stopped at its limit is a failed run. A `simq run` nested inside another runs under the outer run's limit.

## See the queue

`simq status` lists each slot's holder (pid, phase, start time, session, device, cwd, command, time limit and the time left), the waiters in the order they will get slots, and the booted simulators no slot holds, with their state when it is not `Booted` (a device stuck `Shutting Down`). A device that a simq run booted is marked as such when the run was killed with SIGKILL before shutting it down, or when its shutdown failed or timed out; the mark goes once the device is seen shut down. simq never shuts down or kills what it lists; it only reports.

## The hook

`bin/simq-guard` is an optional Claude Code PreToolUse hook on Bash, registered by its full path in `settings.json`:

```json
{"matcher": "Bash", "hooks": [{"type": "command", "command": "\"<skill folder>/bin/simq-guard\"", "timeout": 10}]}
```

It refuses Bash commands that run `xcodebuild test` / `test-without-building`, `simctl boot` or `simctl bootstatus -b` outside `simq run`, and says how to wrap them. The message writes simq at the path the hook was registered with; set `SIMQ_COMMAND` in the hook's command to write it another way, for example to match a permission rule. The agent-guard skill runs the same check from Codex and Antigravity hooks. It looks at what each command in the line runs, so builds, `simctl list` / `shutdown` / `io`, macOS-destination tests and text that only mentions these commands (commit messages, heredoc bodies, grep patterns) pass. It cannot see inside scripts.

## Details

- Slots are `flock(2)` locks on `${XDG_STATE_HOME:-~/.local/state}/simq/slot-<n>.lock`; the kernel drops a lock when its holder exits, even on SIGKILL. Waiters hold a lock on their ticket under `waiters/`, so a killed waiter leaves the queue as well.
- Sessions take turns, so one session's queued runs cannot keep another's short run waiting behind them. A free slot goes to a waiter of the session that holds the fewest slots, then of the session that got a slot longest ago, then to that session's oldest run; a session alone in the queue gets every free slot. A session is `$SIMQ_SESSION` if set, else `$CLAUDE_CODE_SESSION_ID`, which Claude Code sets; a run without either counts as a session of its own. Agents that set neither can export `SIMQ_SESSION` per session. When each session last got a slot is kept as file times under `served/` for a day.
- The command runs in a process group of its own. simq passes SIGINT, SIGTERM and SIGHUP on to the whole group, kills it on a second signal or 30 s after the first, and when the command exits gives what is left of the group 5 s after SIGTERM before SIGKILL. Processes that leave the group (`setsid`, daemons started through launchd) are not tracked. When simq's stdin is a terminal the command reads `/dev/null`, since outside the terminal's foreground group a read would stop it.
- simq's own `simctl` calls have deadlines, so a wedged simulator or CoreSimulator service cannot hold a slot, and keep everyone waiting on it asleep, without end. The boot has 5 minutes from its start until the device is up: past that simq stops `simctl bootstatus`, says so, shuts the device down if it booted it, releases the slot and exits 125 without running the command. `simctl shutdown` has 2 minutes: past that simq says so, leaves the device as it is for `simq status` to list, and releases the slot all the same; the run keeps its command's exit status. `simctl list` (resolving `--device`, checking the device's state, `simq status`) has 60 s, then simq exits 125.
- `SIMQ_SLOTS` sets the slot count (default 2). Every session must agree on it; set it in the environment the agents run in, not per command. `SIMQ_TIME_LIMIT` sets the default time limit for the runs started where it is set.
