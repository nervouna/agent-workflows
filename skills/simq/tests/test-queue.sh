#!/bin/bash
# simq queue test with fake devices (SIMQ_FAKE_DEVICE=1: no simctl, no boot or shutdown):
# the slot cap holds, a SIGKILLed holder or waiter frees its place, exit statuses pass through,
# a signalled run still takes the shutdown step, what the command starts does not outlive the slot,
# sessions take turns, nested or clashing runs are handled, and a command past its time limit is
# stopped with its slot released. The last cases run without the fake device, against a stand-in
# xcrun on PATH that knows two made-up devices: a simctl call that hangs is stopped at its deadline.
# Usage: tests/test-queue.sh   (state goes to a temp dir under $TMPDIR). Bash 3.2 compatible.
set -u

SIMQ="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)/bin/simq"
T=$(mktemp -d "${TMPDIR:-/tmp}/simq-test.XXXXXX")
# One session unless a test says otherwise, so a run from inside Claude Code and one from a terminal behave alike.
export XDG_STATE_HOME="$T/state" SIMQ_FAKE_DEVICE=1 SIMQ_STATUS_INTERVAL=1 CLAUDE_CODE_SESSION_ID=sess-test
unset SIMQ_TIME_LIMIT
pass=0
failed=0

cleanup() {
  [ -f "$T/a.pid" ] && kill "$(cat "$T/a.pid")" 2>/dev/null
  for f in "$T"/left-*.pid; do [ -f "$f" ] && kill -9 "$(cat "$f")" 2>/dev/null; done
  jobs -p | xargs kill 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT

ok() { pass=$((pass + 1)); echo "ok   $*"; }
not_ok() { failed=$((failed + 1)); echo "FAIL $*"; }
expect() { # expect <description> <condition...>
  local what="$1"
  shift
  if "$@"; then ok "$what"; else not_ok "$what"; fi
}
# Wait up to $1 seconds for the file $2 to exist.
wait_file() {
  local n=0
  while [ ! -e "$2" ] && [ "$n" -lt $(($1 * 10)) ]; do sleep 0.1; n=$((n + 1)); done
  [ -e "$2" ]
}
# True if $3 lies between $1 and $2, both included.
within() { [ "$3" -ge "$1" ] && [ "$3" -le "$2" ]; }
# True once process $1 is gone, waiting up to 1 s for it to be reaped.
gone() {
  local n=0
  while kill -0 "$1" 2>/dev/null; do
    [ "$n" -ge 10 ] && return 1
    sleep 0.1
    n=$((n + 1))
  done
}
# Wait up to $1 seconds for background job $2: its exit status, or 99 after killing it, so that a
# run that hangs fails its case instead of the whole suite.
wait_bounded() {
  local n=0
  while kill -0 "$2" 2>/dev/null && [ "$n" -lt $(($1 * 10)) ]; do sleep 0.1; n=$((n + 1)); done
  if kill -0 "$2" 2>/dev/null; then
    kill -9 "$2"
    wait "$2" 2>/dev/null
    return 99
  fi
  wait "$2"
}
# Run a command for at most $1 seconds, as wait_bounded.
bounded() {
  local limit=$1
  shift
  "$@" &
  wait_bounded "$limit" $!
}

echo "== 4 concurrent runs, 2 slots"
export SIMQ_SLOTS=2
mkdir "$T/running"
# Each command counts the commands running alongside it, itself included.
probe='touch "$0/running/$1"; ls "$0/running" | wc -l | tr -d " " >>"$0/counts"; sleep 3; rm "$0/running/$1"'
start=$(date +%s)
pids=""
for i in 1 2 3 4; do
  "$SIMQ" run --device "fake-$i" -- sh -c "$probe" "$T" "$i" >"$T/run-$i.log" 2>&1 &
  pids="$pids $!"
done
sleep 1.5
"$SIMQ" status >"$T/status.txt"
rcs=""
for p in $pids; do wait "$p"; rcs="$rcs $?"; done
elapsed=$(($(date +%s) - start))
max=$(sort -n "$T/counts" | tail -1)
expect "all 4 runs exit 0 (got$rcs)" [ "$rcs" = " 0 0 0 0" ]
expect "at most 2 commands at once (max seen: $max)" [ "$max" -le 2 ]
expect "both slots were used (max seen: $max)" [ "$max" -eq 2 ]
expect "4 runs of 3 s took two rounds (${elapsed}s)" [ "$elapsed" -ge 6 ]
expect "status lists 2 holders" [ "$(grep -c '^  slot [0-9]: pid' "$T/status.txt")" -eq 2 ]
expect "status lists 2 waiters" grep -q '^waiting (2):' "$T/status.txt"
expect "status shows a holder's cwd, device and command" \
  grep -q "cwd:     $PWD" "$T/status.txt"
grep -q 'device:  fake-' "$T/status.txt" && grep -q 'command: sh -c' "$T/status.txt" &&
  ok "status shows device and command" || not_ok "status shows device and command"
grep -h 'waiting for a free slot' "$T"/run-*.log >/dev/null &&
  ok "waiters print a status line" || not_ok "waiters print a status line"
grep -h 'running since .*time limit in 1h29m), fake-' "$T"/run-*.log >/dev/null &&
  ok "the status line gives each holder's time left" || not_ok "the status line gives each holder's time left"
expect "status shows a holder's default time limit and the time left" \
  [ "$(grep -c '^    limit:   1h30m, 1h29m left$' "$T/status.txt")" -eq 2 ]
expect "status shows a waiter's time limit" [ "$(grep -c '^    limit:   1h30m$' "$T/status.txt")" -eq 2 ]
echo "--- status during the run:"
sed 's/^/    /' "$T/status.txt"

echo "== kill -9 of the holder frees its slot"
export SIMQ_SLOTS=1
"$SIMQ" run --device fake-a -- sh -c 'echo $$ >"$0/a.pid"; exec sleep 60' "$T" >"$T/a.log" 2>&1 &
apid=$!
wait_file 10 "$T/a.pid" || not_ok "holder A started"
"$SIMQ" run --device fake-b -- echo b-ran >"$T/b.log" 2>&1 &
bpid=$!
"$SIMQ" run --device fake-c -- echo c-ran >"$T/c.log" 2>&1 &
cpid=$!
sleep 2.5
expect "B and C wait while A holds the only slot" kill -0 "$bpid" "$cpid"
grep -q "slot 1: pid $apid" "$T/b.log" && ok "B's status line names A as the holder" ||
  not_ok "B's status line names A as the holder"
kill -9 "$cpid"
wait "$cpid" 2>/dev/null
waiters=$("$SIMQ" status | sed -n 's/^waiting (\([0-9]*\)):$/\1/p')
expect "a SIGKILLed waiter leaves the queue (waiting: $waiters)" [ "$waiters" -eq 1 ]
kill -9 "$apid"
wait "$apid" 2>/dev/null
t0=$(date +%s)
wait "$bpid"
brc=$?
dt=$(($(date +%s) - t0))
kill "$(cat "$T/a.pid")" 2>/dev/null && rm "$T/a.pid"
[ "$brc" -eq 0 ] && [ "$dt" -le 5 ] && ok "B gets the slot and runs after A is killed (exit $brc, ${dt}s)" ||
  not_ok "B gets the slot and runs after A is killed (exit $brc, ${dt}s)"
expect "B's command ran" grep -q '^b-ran$' "$T/b.log"
expect "the queue is empty afterwards" sh -c "'$SIMQ' status | grep -q '^waiting (0):' && '$SIMQ' status | grep -q 'slot 1: free'"

echo "== exit status"
"$SIMQ" run --device fake-x -- sh -c 'exit 7' 2>"$T/x.log"
rc=$?
expect "the command's exit status passes through (7, got $rc)" [ "$rc" -eq 7 ]
"$SIMQ" run --device fake-x -- /nonexistent/command 2>/dev/null
rc=$?
expect "a missing command exits 127 (got $rc)" [ "$rc" -eq 127 ]
"$SIMQ" run --device fake-x -- sleep 30 >"$T/term.log" 2>&1 &
tpid=$!
sleep 1.5
kill -TERM "$tpid"
wait "$tpid"
rc=$?
expect "SIGTERM: exit 143 (got $rc)" [ "$rc" -eq 143 ]
expect "SIGTERM: the shutdown step still runs" grep -q 'skipping shutdown' "$T/term.log"
expect "SIGTERM: the slot is released" grep -q 'released slot 1' "$T/term.log"

echo "== what the command starts goes with it"
# SIGTERM reaches the command's whole process group, not only the wrapper.
"$SIMQ" run --device fake-x -- sh -c 'sleep 60 & echo $! >"$0/left-term.pid"; wait' "$T" >"$T/group.log" 2>&1 &
tpid=$!
wait_file 5 "$T/left-term.pid"
sleep 0.5
kill -TERM "$tpid"
wait "$tpid"
expect "SIGTERM reaches what the command started" gone "$(cat "$T/left-term.pid")"
# The command exits and leaves a child behind that ignores SIGTERM.
"$SIMQ" run --device fake-x -- sh -c 'trap "" TERM; sleep 60 & echo $! >"$0/left-exit.pid"' "$T" >"$T/left.log" 2>&1
rc=$?
expect "a command that leaves a child running still exits 0 (got $rc)" [ "$rc" -eq 0 ]
expect "the child it left is gone when simq exits" gone "$(cat "$T/left-exit.pid")"
expect "a child that ignores SIGTERM is killed" grep -q 'killing them' "$T/left.log"
expect "it is stopped before the slot is released" \
  awk '/left running/ { s = NR } /released slot/ { r = NR } END { exit !(s && r && s < r) }' "$T/left.log"

echo "== sessions take turns"
# One slot: A holds it and queues a second run, then B queues one. B goes first, as A had the last turn.
CLAUDE_CODE_SESSION_ID=sess-a "$SIMQ" run --device fake-a1 -- sh -c 'touch "$0/a1.started"; sleep 3' "$T" >"$T/a1.log" 2>&1 &
a1=$!
wait_file 10 "$T/a1.started" || not_ok "A's first run started"
CLAUDE_CODE_SESSION_ID=sess-a "$SIMQ" run --device fake-a2 -- sh -c 'echo a2 >>"$0/order"' "$T" >"$T/a2.log" 2>&1 &
a2=$!
sleep 0.5
# SIMQ_SESSION names B's session and wins over the exported CLAUDE_CODE_SESSION_ID.
SIMQ_SESSION=sess-b "$SIMQ" run --device fake-b1 -- sh -c 'echo b1 >>"$0/order"' "$T" >"$T/b1.log" 2>&1 &
b1=$!
sleep 1
"$SIMQ" status >"$T/turns.txt"
wait "$a1" "$a2" "$b1"
order=$(tr '\n' ' ' <"$T/order")
expect "B's run goes before A's second, which queued first (order: $order)" [ "$order" = "b1 a2 " ]
expect "status lists B's run first" sh -c "grep -A1 '^waiting (2):' '$T/turns.txt' | grep -q '1. pid $b1,'"
expect "status shows each run's session" grep -q 'session: sess-b' "$T/turns.txt"
echo "--- status while A holds the slot:"
sed 's/^/    /' "$T/turns.txt"
# Two slots, both held by A, with A's third run queued before B's: the first slot to free goes to B.
export SIMQ_SLOTS=2
rm -f "$T/order"
CLAUDE_CODE_SESSION_ID=sess-a "$SIMQ" run --device fake-a1 -- sh -c 'touch "$0/a1.started"; sleep 2' "$T" >"$T/a1.log" 2>&1 &
a1=$!
CLAUDE_CODE_SESSION_ID=sess-a "$SIMQ" run --device fake-a2 -- sh -c 'sleep 4; echo a2 >>"$0/order"' "$T" >"$T/a2.log" 2>&1 &
a2=$!
sleep 1
CLAUDE_CODE_SESSION_ID=sess-a "$SIMQ" run --device fake-a3 -- sh -c 'echo a3 >>"$0/order"' "$T" >"$T/a3.log" 2>&1 &
a3=$!
sleep 0.5
CLAUDE_CODE_SESSION_ID=sess-b "$SIMQ" run --device fake-b1 -- sh -c 'echo b1 >>"$0/order"' "$T" >"$T/b1.log" 2>&1 &
b1=$!
wait "$a1" "$a2" "$a3" "$b1"
order=$(tr '\n' ' ' <"$T/order")
expect "a session holding both slots yields the next one to another (order: $order)" [ "$order" = "b1 a3 a2 " ]
export SIMQ_SLOTS=1

echo "== nested and clashing runs"
out=$("$SIMQ" run --device fake-n -- "$SIMQ" run --device fake-n -- echo nested 2>&1)
rc=$?
expect "a nested run for the same device runs directly (exit $rc)" [ "$rc" -eq 0 ]
echo "$out" | grep -q '^nested$' && ok "the nested command ran" || not_ok "the nested command ran"
"$SIMQ" run --device fake-n -- "$SIMQ" run --device fake-other -- true 2>/dev/null
rc=$?
expect "a nested run for another device is refused (exit $rc)" [ "$rc" -eq 125 ]
export SIMQ_SLOTS=2
"$SIMQ" run --device fake-d -- sleep 5 >/dev/null 2>&1 &
dpid=$!
sleep 1.5
"$SIMQ" run --device fake-d -- true 2>"$T/clash.log"
rc=$?
expect "a second run on a device in use is refused (exit $rc)" [ "$rc" -eq 125 ]
expect "the refusal names the holder" grep -q "already in use by slot 1 (pid $dpid" "$T/clash.log"
wait "$dpid"

echo "== time limit"
export SIMQ_SLOTS=1
"$SIMQ" run --device fake-h -- sh -c 'touch "$0/h.started"; sleep 6' "$T" >"$T/h.log" 2>&1 &
hpid=$!
wait_file 10 "$T/h.started" || not_ok "holder H started"
# While H holds the only slot, a bad limit is refused at once, before the run queues.
t0=$(date +%s)
rcs=""
# The last one has 400 digits, too many for a float.
for bad in 5x -1 nan 1e3 "1h 30m" "" "$(printf '9%.0s' $(seq 400))"; do
  "$SIMQ" run --device fake-bad --time-limit "$bad" -- touch "$T/bad.ran" 2>>"$T/bad.log"
  rcs="$rcs $?"
done
SIMQ_TIME_LIMIT=soon "$SIMQ" run --device fake-bad -- touch "$T/bad.ran" 2>>"$T/bad.log"
rcs="$rcs $?"
dt=$(($(date +%s) - t0))
expect "bad limits exit 125 (got$rcs)" [ "$rcs" = " 125 125 125 125 125 125 125 125" ]
expect "bad limits are refused without waiting for the slot (${dt}s)" [ "$dt" -le 4 ]
expect "the command of a refused run never runs" [ ! -e "$T/bad.ran" ]
expect "the refusal names the bad value" grep -q "SIMQ_TIME_LIMIT 'soon' is not a duration" "$T/bad.log"
# The limit counts from the command's start: this run waits longer than its limit for H.
"$SIMQ" run --device fake-q --time-limit 2s -- sh -c 'sleep 1; echo q-ran' >"$T/q.log" 2>&1
rc=$?
expect "time in the queue does not count toward the limit (exit $rc)" [ "$rc" -eq 0 ]
expect "that run queued behind H" grep -q 'got slot 1 after [3-9]s' "$T/q.log"
expect "its command ran to the end" grep -q '^q-ran$' "$T/q.log"
wait "$hpid"

export SIMQ_SLOTS=2
# A command that ignores SIGTERM, as a hung test run may, is killed GRACE (30 s) after the
# SIGTERM. It keeps one slot while the cases below use the other.
t_stuck=$(date +%s)
"$SIMQ" run --device fake-stuck --time-limit 1s -- \
  sh -c 'trap "" TERM; sleep 60 & echo $! >"$0/left-stuck.pid"; wait' "$T" >"$T/stuck.log" 2>&1 &
stuck=$!
wait_file 10 "$T/left-stuck.pid" || not_ok "the stuck command started"
# A command that sleeps past its limit, with a background child, ends at the SIGTERM.
t0=$(date +%s)
"$SIMQ" run --device fake-t --time-limit 2s -- sh -c 'sleep 60 & echo $! >"$0/left-limit.pid"; wait' "$T" \
  >"$T/limit.log" 2>&1
rc=$?
dt=$(($(date +%s) - t0))
expect "a command past its time limit exits 124 (got $rc)" [ "$rc" -eq 124 ]
expect "it is stopped within the limit plus the grace period (${dt}s)" within 1 35 "$dt"
expect "stderr names the limit and the command" grep -q 'ran past its time limit of 2s: sh -c' "$T/limit.log"
expect "the background child it started is gone" gone "$(cat "$T/left-limit.pid")"
expect "its slot is released" grep -q 'released slot' "$T/limit.log"
expect "the last line says why simq exits 124" sh -c "tail -1 '$T/limit.log' | grep -q '^simq: exit 124: the command ran past'"
"$SIMQ" status >"$T/limit-status.txt"
expect "the stuck run holds the only busy slot" [ "$(grep -c '^  slot [0-9]: pid' "$T/limit-status.txt")" -eq 1 ]
expect "status shows the stuck run stopping at its limit" \
  sh -c "grep -q ': pid $stuck, stopping since' '$T/limit-status.txt' && grep -q '^    limit:   1s, reached: stopping the command$' '$T/limit-status.txt'"
# A command that ends inside its limit keeps its own exit status.
"$SIMQ" run --device fake-t --time-limit 30s -- sh -c 'exit 3' 2>"$T/inside.log"
rc=$?
expect "a command inside its limit keeps its exit status (3, got $rc)" [ "$rc" -eq 3 ]
expect "and simq says nothing about the limit" sh -c "! grep -q 'time limit' '$T/inside.log'"
# $SIMQ_TIME_LIMIT sets the limit, --time-limit wins over it, and 0 means none.
SIMQ_TIME_LIMIT=1 "$SIMQ" run --device fake-t -- sleep 10 2>/dev/null
rc=$?
expect "SIMQ_TIME_LIMIT sets the limit (exit $rc)" [ "$rc" -eq 124 ]
SIMQ_TIME_LIMIT=1 "$SIMQ" run --device fake-t --time-limit=0 -- sh -c 'touch "$0/none.started"; sleep 2.5' "$T" \
  2>/dev/null &
npid=$!
wait_file 10 "$T/none.started"
"$SIMQ" status >"$T/none-status.txt"
wait "$npid"
rc=$?
expect "--time-limit 0 overrides SIMQ_TIME_LIMIT and sets no limit (exit $rc)" [ "$rc" -eq 0 ]
expect "status shows no limit" grep -q '^    limit:   none$' "$T/none-status.txt"
wait "$stuck"
rc=$?
dt=$(($(date +%s) - t_stuck))
expect "a command that ignores SIGTERM exits 124 too (got $rc)" [ "$rc" -eq 124 ]
expect "it is killed after the grace period (${dt}s, limit 1s + grace 30s)" within 30 40 "$dt"
expect "simq says it kills it" grep -q 'still running 30s after SIGTERM; killing it' "$T/stuck.log"
expect "what it started is gone" gone "$(cat "$T/left-stuck.pid")"
expect "both slots are free afterwards" [ "$("$SIMQ" status | grep -c ': free$')" -eq 2 ]
echo "--- the stuck run's output:"
sed 's/^/    /' "$T/stuck.log"

echo "== simctl deadlines, through a stand-in xcrun"
# These runs go without the fake device, so simq's own simctl calls happen, but against a
# stand-in xcrun first on PATH. Its two devices are made up: were the real xcrun reached
# instead, simq would find no such device and exit 125 before booting anything.
mkdir "$T/stub"
cat >"$T/stub/xcrun" <<EOF
#!/bin/bash
# Stand-in for xcrun: simctl list, bootstatus and shutdown for SIMQ-STUB-1 and SIMQ-STUB-2, with
# each device's state in a file. \$STUB_HANG names the subcommand that hangs instead.
S="$T/stub"
EOF
cat >>"$T/stub/xcrun" <<'EOF'
[ "$1" = simctl ] || { echo "stand-in xcrun: unexpected call: $*" >&2; exit 64; }
hang() { echo $$ >"$S/../left-stub-$1.pid"; exec sleep 60; }
case "$2" in
  list)
    [ "${STUB_HANG:-}" = list ] && hang list
    printf '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-0":['
    sep=
    for u in SIMQ-STUB-1 SIMQ-STUB-2; do
      state=$(cat "$S/$u.state" 2>/dev/null || echo Shutdown)
      printf '%s{"udid":"%s","name":"%s","state":"%s","isAvailable":true}' "$sep" "$u" "$u" "$state"
      sep=,
    done
    echo ']}}' ;;
  bootstatus)
    echo Booting >"$S/$3.state"
    [ "${STUB_HANG:-}" = bootstatus ] && hang bootstatus
    echo Booted >"$S/$3.state" ;;
  shutdown)
    echo "Shutting Down" >"$S/$3.state"
    [ "${STUB_HANG:-}" = shutdown ] && hang shutdown
    echo Shutdown >"$S/$3.state" ;;
  *) echo "stand-in xcrun: unexpected call: $*" >&2; exit 64 ;;
esac
EOF
chmod +x "$T/stub/xcrun"
# simq with deadlines short enough to wait out: bin/simq loaded as a module, its three simctl
# deadlines lowered, then run as the command would be. No bytecode is written next to it.
cat >"$T/simq-short" <<EOF
#!/usr/bin/env python3
import sys
import types

path = """$SIMQ"""
simq = types.ModuleType("simq")
simq.__file__ = path
with open(path) as f:
    exec(compile(f.read(), path, "exec"), simq.__dict__)
for name, seconds in (("BOOT_TIMEOUT", 5), ("SHUTDOWN_TIMEOUT", 2), ("LIST_TIMEOUT", 1)):
    if not hasattr(simq, name):
        sys.exit("simq-short: %s has no %s" % (path, name))
    setattr(simq, name, seconds)
sys.exit(simq.main(sys.argv[1:]))
EOF
chmod +x "$T/simq-short"
SHORT="$T/simq-short"
export SIMQ_FAKE_DEVICE=0 SIMQ_SLOTS=1 PATH="$T/stub:$PATH"
if [ "$(command -v xcrun)" != "$T/stub/xcrun" ]; then
  not_ok "xcrun is the stand-in on PATH (got $(command -v xcrun)); skipping the cases that need it"
  echo "queue: $pass passed, $failed failed"
  exit 1
fi
state() { cat "$T/stub/$1.state" 2>/dev/null || echo Shutdown; }

# The stand-in boots the device before the command runs and shuts it down after.
bounded 20 "$SHORT" run --device SIMQ-STUB-1 -- sh -c 'cat "$0/stub/$SIMQ_DEVICE.state"' "$T" \
  >"$T/stub-ok.log" 2>&1
rc=$?
expect "a run through the stand-in xcrun exits 0 (got $rc)" [ "$rc" -eq 0 ]
expect "the command saw the device booted" grep -q '^Booted$' "$T/stub-ok.log"
expect "the device is shut down after the run (state: $(state SIMQ-STUB-1))" [ "$(state SIMQ-STUB-1)" = Shutdown ]

# simctl list hangs: the run ends before it queues, and so does status.
t0=$(date +%s)
STUB_HANG=list bounded 20 "$SHORT" run --device SIMQ-STUB-1 -- touch "$T/list.ran" >"$T/list.log" 2>&1
rc=$?
dt=$(($(date +%s) - t0))
expect "a hung simctl list ends the run with 125 (got $rc)" [ "$rc" -eq 125 ]
expect "at its 1 s deadline (${dt}s)" within 0 15 "$dt"
expect "the message names the call that hung" grep -q '`xcrun simctl list devices -j` did not finish within 1s' "$T/list.log"
expect "the command never ran" [ ! -e "$T/list.ran" ]
expect "the hung simctl list is gone" gone "$(cat "$T/left-stub-list.pid")"
STUB_HANG=list bounded 20 "$SHORT" status >"$T/list-status.txt" 2>&1
rc=$?
expect "status with a hung simctl list exits 125 (got $rc)" [ "$rc" -eq 125 ]

# simctl bootstatus hangs: the run gives up on the boot, still shuts the device down and frees the slot.
t0=$(date +%s)
STUB_HANG=bootstatus "$SHORT" run --device SIMQ-STUB-1 -- touch "$T/boot.ran" >"$T/boot.log" 2>&1 &
bpid=$!
wait_file 10 "$T/left-stub-bootstatus.pid" || not_ok "the stand-in's bootstatus started"
"$SHORT" status >"$T/boot-status.txt" 2>&1
wait_bounded 30 "$bpid"
rc=$?
dt=$(($(date +%s) - t0))
expect "a hung boot ends the run with 125 (got $rc)" [ "$rc" -eq 125 ]
expect "at its 5 s deadline (${dt}s)" within 4 15 "$dt"
expect "status showed the run booting" grep -q "slot 1: pid $bpid, booting since" "$T/boot-status.txt"
expect "stderr says the device did not come up" grep -q 'SIMQ-STUB-1 was not up 5s after simq started booting it' "$T/boot.log"
expect "the hung bootstatus is gone" gone "$(cat "$T/left-stub-bootstatus.pid")"
expect "the command never ran" [ ! -e "$T/boot.ran" ]
expect "the device it began to boot is shut down (state: $(state SIMQ-STUB-1))" [ "$(state SIMQ-STUB-1)" = Shutdown ]
expect "the slot is released" grep -q 'released slot 1' "$T/boot.log"
expect "the last line says why simq exits 125" sh -c "tail -1 '$T/boot.log' | grep -q '^simq: exit 125: SIMQ-STUB-1 was not up'"

# simctl shutdown hangs: the run keeps its command's status and frees the slot; status keeps
# showing the device until it is shut down.
t0=$(date +%s)
STUB_HANG=shutdown bounded 30 "$SHORT" run --device SIMQ-STUB-2 -- sh -c 'exit 3' >"$T/down.log" 2>&1
rc=$?
dt=$(($(date +%s) - t0))
expect "a hung shutdown keeps the command's exit status (3, got $rc)" [ "$rc" -eq 3 ]
expect "and gives up at its 2 s deadline (${dt}s)" within 1 15 "$dt"
expect "stderr says the device is left up" \
  grep -q 'could not shut down SIMQ-STUB-2: `xcrun simctl shutdown SIMQ-STUB-2` did not finish within 2s' "$T/down.log"
expect "the hung shutdown is gone" gone "$(cat "$T/left-stub-shutdown.pid")"
expect "the slot is released" grep -q 'released slot 1' "$T/down.log"
"$SHORT" status >"$T/down-status.txt" 2>&1
expect "status lists the device, still shutting down, as the run's" \
  grep -q '^  SIMQ-STUB-2 SIMQ-STUB-2 (iOS 18.0), shutting down - booted by simq pid [0-9]*, which could not shut it down' \
  "$T/down-status.txt"
# The device stays up. The next run on it gets the slot and uses the device as it is; neither
# that run nor a status while it holds the device drops the mark.
echo Booted >"$T/stub/SIMQ-STUB-2.state"
bounded 20 "$SHORT" run --device SIMQ-STUB-2 -- "$SHORT" status >"$T/during-status.txt" 2>/dev/null
rc=$?
expect "the next run gets the slot (exit $rc)" [ "$rc" -eq 0 ]
expect "and the status it ran saw it hold the device" grep -q '^    device:  SIMQ-STUB-2$' "$T/during-status.txt"
"$SHORT" status >"$T/after-status.txt" 2>&1
expect "the device is still marked as the hung run's after that run" \
  grep -q '^  SIMQ-STUB-2 SIMQ-STUB-2 (iOS 18.0) - booted by simq pid [0-9]*, which could not shut it down' \
  "$T/after-status.txt"
# Once the device is down, status forgets the run: booted again later, it is no longer the run's.
echo Shutdown >"$T/stub/SIMQ-STUB-2.state"
"$SHORT" status >/dev/null 2>&1
echo Booted >"$T/stub/SIMQ-STUB-2.state"
"$SHORT" status >"$T/later-status.txt" 2>&1
expect "status forgets the run once its device was seen shut down" \
  grep -q '^  SIMQ-STUB-2 SIMQ-STUB-2 (iOS 18.0)$' "$T/later-status.txt"
echo "--- status after the hung shutdown:"
sed 's/^/    /' "$T/down-status.txt"

echo "queue: $pass passed, $failed failed"
[ "$failed" -eq 0 ]
