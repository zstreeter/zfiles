#!/usr/bin/env bash
# Offline integration checks: upstream HEAD, preserved edits, and shared harness links.
set -euo pipefail
readarray -t git_env < <(git rev-parse --local-env-vars)
unset "${git_env[@]}"
REPO=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/config" XDG_DATA_HOME="$T/home/data"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid
export SKILLS_SYNC_REPOS="$T/sources"
export PATH=/usr/bin:/bin
mkdir -p "$HOME" "$HOME/.claude" "$HOME/.codex" "$HOME/.gemini/config"
BIN="$REPO/common/stow/scripts/.local/bin"
fail() { echo "skills: FAIL $*" >&2; exit 1; }
sync_skills() { "$BIN/skills-sync" "$@" >"$T/log" 2>&1 || { cat "$T/log" >&2; return 1; }; }
reject() { if "$BIN/skills-sync" "$@" >"$T/log" 2>&1; then fail "unexpected success: $*"; fi; }

git init -q --bare --initial-branch=main "$T/upstream"
git clone -q "$T/upstream" "$T/author" 2>/dev/null
mkdir -p "$T/author/skills/group/one"
printf -- '---\nname: one\ndescription: Test skill.\n---\nVersion one\n' > "$T/author/skills/group/one/SKILL.md"
git -C "$T/author" add .
git -C "$T/author" commit -qm initial
git -C "$T/author" push -q origin main
CHECKOUT="$HOME/source with spaces"
printf '%s|skills|~/source with spaces\n' "$T/upstream" > "$SKILLS_SYNC_REPOS"
reject --check
[[ ! -e $CHECKOUT ]] || fail '--check cloned a missing repo'
sync_skills
for target in .agents .claude .codex .gemini/config; do
    cmp "$HOME/$target/skills/one/SKILL.md" "$T/author/skills/group/one/SKILL.md" || fail "missing skill in $target"
done
sync_skills --check
sync_skills
"$BIN/agent-skills" --list > "$T/list"
grep -q antigravity "$T/list" || fail 'missing Antigravity column'
grep -q opencode "$T/list" || fail 'missing OpenCode column'

# Check is read-only for checkout files and links; sync propagates a fast-forward.
printf 'Version two\n' >> "$T/author/skills/group/one/SKILL.md"
git -C "$T/author" commit -qam second
git -C "$T/author" push -q origin main
before=$(git -C "$CHECKOUT" rev-parse HEAD)
reject --check
[[ $(git -C "$CHECKOUT" rev-parse HEAD) == "$before" ]] || fail '--check moved HEAD'
sync_skills
cmp "$HOME/.gemini/config/skills/one/SKILL.md" "$T/author/skills/group/one/SKILL.md" || fail 'fast-forward not visible'

# Dirty, detached, wrong-branch, and locally ahead repos must never look current.
printf 'local edit\n' >> "$CHECKOUT/skills/group/one/SKILL.md"
reject
reject --check
grep -q 'local edit' "$CHECKOUT/skills/group/one/SKILL.md" || fail 'local edit lost'
git -C "$CHECKOUT" restore .
git -C "$CHECKOUT" rm -q skills/group/one/SKILL.md
reject
for target in .agents .claude .codex .gemini/config; do
    [[ -L $HOME/$target/skills/one ]] || fail "dirty checkout lost its link in $target"
done
git -C "$CHECKOUT" restore --staged .
git -C "$CHECKOUT" restore .
printf 'untracked\n' > "$CHECKOUT/untracked"
reject
rm "$CHECKOUT/untracked"
git -C "$CHECKOUT" checkout -q --detach
reject
git -C "$CHECKOUT" checkout -q -b feature
reject
git -C "$CHECKOUT" checkout -q main
printf 'local commit\n' >> "$CHECKOUT/skills/group/one/SKILL.md"
git -C "$CHECKOUT" commit -qam local
local_head=$(git -C "$CHECKOUT" rev-parse HEAD)
reject
[[ $(git -C "$CHECKOUT" rev-parse HEAD) == "$local_head" ]] || fail 'local commit lost'
# Save local work on another branch, then restore the fixture's main branch.
git -C "$CHECKOUT" branch saved-local
git -C "$CHECKOUT" checkout -q --detach origin/main
git -C "$CHECKOUT" branch -f main origin/main
git -C "$CHECKOUT" checkout -q main

# New skills link, removed skills prune only managed links, and overrides survive.
mkdir -p "$T/author/skills/two" "$HOME/.codex/skills/two"
printf 'local override\n' > "$HOME/.codex/skills/two/SKILL.md"
cp "$T/author/skills/group/one/SKILL.md" "$T/author/skills/two/SKILL.md"
git -C "$T/author" rm -qr skills/group/one
git -C "$T/author" add .
git -C "$T/author" commit -qm rename
git -C "$T/author" push -q origin main
ln -s "$T/missing" "$HOME/.agents/skills/custom-broken"
ln -s "$T/missing" "$HOME/.claude/skills/custom-broken"
sync_skills
[[ -L $HOME/.agents/skills/custom-broken && -L $HOME/.claude/skills/custom-broken ]] || fail 'unrelated broken links removed'
for target in .agents .claude .codex .gemini/config; do
    [[ ! -L $HOME/$target/skills/one ]] || fail "stale link in $target"
done
grep -q 'local override' "$HOME/.codex/skills/two/SKILL.md" || fail 'override replaced'
"$BIN/agent-skills" --list > "$T/list"
grep '^two ' "$T/list" | grep -q local || fail 'override not reported'

# A moved skill updates its link even if the old directory retains supporting files.
mkdir -p "$T/author/skills/relocated/two"
git -C "$T/author" mv skills/two/SKILL.md skills/relocated/two/SKILL.md
mkdir -p "$T/author/skills/two"
printf 'Moved upstream.\n' > "$T/author/skills/two/README.md"
git -C "$T/author" add .
git -C "$T/author" commit -qm relocate
git -C "$T/author" push -q origin main
sync_skills
[[ $(readlink "$HOME/.agents/skills/two") == "$CHECKOUT/skills/relocated/two" ]] || fail 'relocated skill not linked'
cmp "$HOME/.gemini/config/skills/two/SKILL.md" "$T/author/skills/relocated/two/SKILL.md" || fail 'relocation not visible in harness'

# Duplicate names inside one source must not replace an already linked skill.
original=$(readlink "$HOME/.agents/skills/two")
mkdir -p "$T/author/skills/nested/two"
cp "$T/author/skills/relocated/two/SKILL.md" "$T/author/skills/nested/two/SKILL.md"
git -C "$T/author" add .
git -C "$T/author" commit -qm duplicate
git -C "$T/author" push -q origin main
reject
grep -q 'duplicate skill name two' "$T/log" || fail 'duplicate name not reported'
[[ $(readlink "$HOME/.agents/skills/two") == "$original" ]] || fail 'duplicate replaced existing link'
git -C "$T/author" rm -qr skills/nested
git -C "$T/author" commit -qm remove-duplicate
git -C "$T/author" push -q origin main
sync_skills

# Removing only SKILL.md retires the links even when supporting files remain.
mkdir -p "$T/author/skills/retired"
cp "$T/author/skills/relocated/two/SKILL.md" "$T/author/skills/retired/SKILL.md"
printf 'Supporting files.\n' > "$T/author/skills/retired/README.md"
git -C "$T/author" add .
git -C "$T/author" commit -qm add-retired
git -C "$T/author" push -q origin main
sync_skills
git -C "$T/author" rm -q skills/retired/SKILL.md
git -C "$T/author" commit -qm retire-skill
git -C "$T/author" push -q origin main
sync_skills
for target in .agents .claude .codex .gemini/config; do
    [[ ! -L $HOME/$target/skills/retired ]] || fail "retired skill remains in $target"
done

# Shared name collisions fail visibly, without moving a handwritten skill.
rm "$HOME/.agents/skills/two"
mkdir "$HOME/.agents/skills/two"
printf 'handwritten\n' > "$HOME/.agents/skills/two/SKILL.md"
reject
grep -q handwritten "$HOME/.agents/skills/two/SKILL.md" || fail 'shared override replaced'

# Verify remote default-branch changes and mismatched/unreachable origins.
git -C "$T/author" branch next
git -C "$T/author" push -q origin next
git --git-dir="$T/upstream" symbolic-ref HEAD refs/heads/next
reject --check
grep -q 'instead of next' "$T/log" || fail 'did not query new default branch'
git --git-dir="$T/upstream" symbolic-ref HEAD refs/heads/main
git -C "$CHECKOUT" remote set-url origin "$T/other"
reject --check
grep -q 'origin does not match' "$T/log" || fail 'wrong origin not detected'
git -C "$CHECKOUT" remote set-url origin "$T/upstream"
mv "$T/upstream" "$T/unavailable"
reject --check
grep -q 'cannot query upstream HEAD' "$T/log" || fail 'network failure not reported'

# A single SKILL.md at the repository root installs and remains idempotent.
git init -q --initial-branch=main "$T/root-upstream"
printf -- '---\nname: root-skill\ndescription: Root skill.\n---\n' > "$T/root-upstream/SKILL.md"
git -C "$T/root-upstream" add .
git -C "$T/root-upstream" commit -qm root-skill
printf '%s|.|~/root-skill\n' "$T/root-upstream" > "$SKILLS_SYNC_REPOS"
sync_skills
sync_skills
sync_skills --check
cmp "$HOME/.gemini/config/skills/root-skill/SKILL.md" "$T/root-upstream/SKILL.md" || fail 'root skill not shared'

# A checkout path may itself be a symlink; root discovery must follow it.
mv "$HOME/root-skill" "$HOME/root-actual"
ln -s "$HOME/root-actual" "$HOME/root-skill"
rm "$HOME/.agents/skills/root-skill"
sync_skills
cmp "$HOME/.gemini/config/skills/root-skill/SKILL.md" "$T/root-upstream/SKILL.md" || fail 'symlinked root skill not shared'

printf 'skills: ok\n'
