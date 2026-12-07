#!/bin/bash
# Cases for the simq PreToolUse hook: which Bash commands it refuses and which it lets through.
# Usage: tests/test-guard.sh   (macOS; needs jq). Bash 3.2 compatible.
set -u

GUARD="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)/bin/simq-guard"
U=7D393286-8E05-4E9C-9D70-FAD1C84BC6F1
SIMQ='"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/simq/bin/simq"'
pass=0
failed=0

check() {
  local want="$1" cmd="$2" out rc got
  out=$(jq -n --arg c "$cmd" '{tool_name: "Bash", tool_input: {command: $c}}' | "$GUARD" 2>&1)
  rc=$?
  case $rc in
    0) got=allow ;;
    2) got=block ;;
    *) got="exit $rc" ;;
  esac
  if [ "$got" = "$want" ]; then
    pass=$((pass + 1))
  else
    failed=$((failed + 1))
    printf 'FAIL want %s, got %s:\n  %s\n%s\n' "$want" "$got" "$cmd" "$out"
  fi
}

# Refused: simulator tests and boots outside simq.
check block "xcodebuild test -scheme Alfred -destination 'platform=iOS Simulator,name=iPhone 18 Pro'"
check block "xcodebuild -workspace A.xcworkspace -scheme A test-without-building -destination id=$U"
check block "cd ios && xcodebuild -scheme Alfred -destination id=$U test | xcbeautify"
check block "set -o pipefail && NSUnbufferedIO=YES xcrun xcodebuild test -scheme A 2>&1 | tee log.txt"
check block "xcodebuild -scheme A -destination id=$U -only-testing:AlfredUITests/LoginTests test"
check block "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild -scheme A test"
check block "env DEVELOPER_DIR=/Applications/Xcode.app xcodebuild test -scheme A"
check block "timeout 900 xcodebuild test -scheme A"
check block $'xcodebuild build-for-testing -scheme A\nxcodebuild test-without-building -scheme A'
check block "xcrun simctl boot $U"
check block "xcrun simctl bootstatus $U -b"
check block "xcrun simctl list devices | awk '/Shutdown/ {print \$2}' | xargs -I{} xcrun simctl boot {}"
check block "bash -c 'xcodebuild test -scheme A'"
check block "bash -lc \"cd ios; xcrun simctl boot $U\""
check block "echo \"\$(xcrun simctl boot $U)\""
check block "$SIMQ run --device $U -- xcodebuild build -scheme A && xcodebuild test -scheme A"
check block "$SIMQ run --device $U --time-limit 45m -- xcodebuild build -scheme A && xcodebuild test -scheme A"
check block "if true; then xcodebuild test -scheme A; fi"

# Let through: builds, other simctl commands, wrapped runs, and text that only mentions them.
check allow "xcodebuild build -scheme Alfred -destination 'generic/platform=iOS Simulator'"
check allow "xcodebuild build-for-testing -scheme Alfred -destination id=$U"
check allow "xcodebuild -scheme test build"
check allow "xcodebuild -list -project Alfred.xcodeproj"
check allow "xcodebuild -showdestinations -scheme A"
check allow "xcodebuild -version"
check allow "xcodebuild test -scheme MacApp -destination 'platform=macOS'"
check allow "xcrun simctl list devices booted"
check allow "xcrun simctl shutdown $U"
check allow "xcrun simctl io $U screenshot shot.png"
check allow "xcrun simctl bootstatus $U"
check allow "xcrun simctl create simq-test com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro com.apple.CoreSimulator.SimRuntime.iOS-27-0"
check allow "xcrun simctl install $U Alfred.app && xcrun simctl launch $U io.example.alfred"
check allow "xcrun -f xcodebuild"
check allow "$SIMQ run --device $U -- xcodebuild test -scheme A -destination id=$U"
check allow "$SIMQ run --device $U --time-limit 45m -- xcodebuild test -scheme A -destination id=$U"
check allow "$SIMQ run --time-limit=2h --device=$U -- xcodebuild test -scheme A -destination id=$U"
check allow "$SIMQ status"
check allow "cd ios && simq run --device $U -- bash -c 'xcodebuild build-for-testing -scheme A && xcodebuild test-without-building -scheme A'"
check allow "simq run --device \"\$(cat .udid)\" -- xcodebuild test -scheme A 2>&1 | tail -50"
check allow "git commit -m \"Run xcodebuild test through simq\""
check allow $'gh pr create --title T --body "$(cat <<\'EOF\'\n## Test plan\nxcodebuild test -scheme Alfred -destination "id='"$U"$'"\nxcrun simctl boot X\nEOF\n)"'
check allow $'cat > scripts/ui-test.sh <<\'EOF\'\nxcodebuild test -scheme A\nEOF\nchmod +x scripts/ui-test.sh'
check allow "grep -rn 'xcodebuild test' docs/"
check allow $'# xcodebuild test runs later, through simq\nls'
check allow "ps aux | grep xcodebuild"
check allow "swift test"
check allow "pgrep -fl 'simctl boot'"

# The refusal names simq next to the guard, or $SIMQ_COMMAND when it is set.
msg=$(jq -n '{tool_name: "Bash", tool_input: {command: "xcodebuild test -scheme A"}}' | "$GUARD" 2>&1)
case $msg in
  *"\"$(dirname "$GUARD")/simq\" run --device"*) pass=$((pass + 1)) ;;
  *) failed=$((failed + 1)); printf 'FAIL refusal does not name simq next to the guard:\n%s\n' "$msg" ;;
esac
msg=$(jq -n '{tool_name: "Bash", tool_input: {command: "xcodebuild test -scheme A"}}' | SIMQ_COMMAND=my-simq "$GUARD" 2>&1)
case $msg in
  *"my-simq run --device"*) pass=$((pass + 1)) ;;
  *) failed=$((failed + 1)); printf 'FAIL refusal ignores SIMQ_COMMAND:\n%s\n' "$msg" ;;
esac

echo "guard: $pass passed, $failed failed"
[ "$failed" -eq 0 ]
