#!/bin/bash
# simq queue test with fake devices (SIMQ_FAKE_DEVICE=1: no simctl, no boot or shutdown):
# the slot cap holds, a SIGKILLed holder or waiter frees its place, exit statuses pass through,
# a signalled run still takes the shutdown step, what the command starts does not outlive the slot,
# sessions take turns, and nested or clashing runs are handled.
# Usage: tests/test-queue.sh   (state goes to a temp dir under $TMPDIR). Bash 3.2 compatible.
set -u

SIMQ="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)/bin/simq"
T=$(mktemp -d "${TMPDIR:-/tmp}/simq-test.XXXXXX")
# One session unless a test says otherwise, so a run from inside Claude Code and one from a terminal behave alike.
export XDG_STATE_HOME="$T/state" SIMQ_FAKE_DEVICE=1 SIMQ_STATUS_INTERVAL=1 CLAUDE_CODE_SESSION_ID=sess-test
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
# True once process $1 is gone, waiting up to 1 s for it to be reaped.
gone() {
  local n=0
  while kill -0 "$1" 2>/dev/null; do
    [ "$n" -ge 10 ] && return 1
    sleep 0.1
    n=$((n + 1))
  done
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

echo "queue: $pass passed, $failed failed"
[ "$failed" -eq 0 ]
