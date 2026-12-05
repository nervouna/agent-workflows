#!/bin/sh
# Install the public skills with the released Skills CLI into temporary projects and
# compare the installed copies with this checkout. Needs Node.js, npm, Git and network.
# It writes only under a new temporary folder, never to global skill folders.
set -eu

skill_source=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
public_names=$(cd "$skill_source/skills" && for entry in */SKILL.md; do dirname "$entry"; done | sort)
smoke_root=$(mktemp -d)
single_target="$smoke_root/single"
all_target="$smoke_root/all"
mkdir "$single_target" "$all_target"
status_before=$(git -C "$skill_source" status --porcelain)

fail() {
  echo "FAIL: $*" >&2
  echo "work folder kept: $smoke_root" >&2
  exit 1
}

# Empty environments leave out credentials and internal-discovery overrides; npm's cache
# and config and the CLI's state stay in the work folder.
smoke_env() {
  env -i PATH="$PATH" TMPDIR="$smoke_root" \
    XDG_STATE_HOME="$smoke_root/state" \
    DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 \
    npm_config_cache="$smoke_root/npm-cache" \
    npm_config_userconfig=/dev/null \
    npm_config_globalconfig="$smoke_root/no-global.npmrc" "$@"
}

version=$(smoke_env npm view skills version)
echo "skills $version (engines: $(smoke_env npm view "skills@$version" engines --json | tr -d ' \n')), node $(node --version)"
cli() { smoke_env npx --yes "skills@$version" "$@"; }

default_list=$(cli add "$skill_source" --list 2>&1)
internal_list=$(smoke_env env INSTALL_INTERNAL_SKILLS=1 npx --yes "skills@$version" add "$skill_source" --list 2>&1)
for name in $public_names; do
  printf '%s\n' "$default_list" | grep -q -- "$name" || fail "--list does not show $name"
done
if printf '%s\n' "$default_list" | grep -q maintain-codex-agents; then
  fail "--list shows the internal skill"
fi
printf '%s\n' "$internal_list" | grep -q maintain-codex-agents ||
  fail "--list with INSTALL_INTERNAL_SKILLS=1 does not show the internal skill"

(cd "$single_target" && cli add "$skill_source" --skill app-icon-design -a claude-code --yes) >/dev/null
(cd "$all_target" && cli add "$skill_source" --skill '*' -a claude-code -a codex --yes) >/dev/null

installed_names() {
  find "$1" -mindepth 1 -maxdepth 1 -exec basename {} \; | sort
}
[ "$(installed_names "$single_target/.claude/skills")" = app-icon-design ] ||
  fail "one-skill install: unexpected skills in .claude/skills"
[ ! -e "$single_target/.agents" ] || fail "one-skill install for Claude Code wrote .agents"
[ "$(installed_names "$all_target/.agents/skills")" = "$public_names" ] ||
  fail "all-skills install: .agents/skills does not hold exactly the public skills"
[ "$(installed_names "$all_target/.claude/skills")" = "$public_names" ] ||
  fail "all-skills install: .claude/skills does not hold exactly the public skills"
[ -f "$single_target/skills-lock.json" ] && [ -f "$all_target/skills-lock.json" ] ||
  fail "a project install wrote no skills-lock.json"
[ -z "$(find "$single_target/.claude" "$all_target/.agents" -type l -print)" ] ||
  fail "installed payloads contain links"
diff -r "$skill_source/skills/app-icon-design" "$single_target/.claude/skills/app-icon-design" ||
  fail "one-skill install differs from the checkout"
for name in $public_names; do
  [ "$(readlink "$all_target/.claude/skills/$name")" = "../../.agents/skills/$name" ] ||
    fail ".claude/skills/$name is not a link to the .agents copy"
  diff -r "$skill_source/skills/$name" "$all_target/.agents/skills/$name" ||
    fail "installed $name differs from the checkout"
done
# diff -r compares content only: check that scripts keep their executable bit.
git -C "$skill_source" ls-files -s skills | awk '$1 == "100755" {print $4}' |
  while read -r script; do
    [ -x "$all_target/.agents/$script" ] || fail "$script lost its executable bit"
  done
[ "$(git -C "$skill_source" status --porcelain)" = "$status_before" ] ||
  fail "the checkout changed during the check"

echo "pass: $(printf '%s\n' "$public_names" | wc -l | tr -d ' ') public skills install as in the checkout"
echo "work folder: $smoke_root"
