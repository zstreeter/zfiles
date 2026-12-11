#!/usr/bin/env bash
# Offline installer/service fixtures: never touch the host's Rex or user manager.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/bin"
# A system-installed /usr/bin/rex must be unreachable in missing-binary cases.
for utility in bash sh mktemp rm mkdir cp touch cat; do
    ln -s "$(command -v "$utility")" "$T/bin/$utility"
done
cat > "$T/bin/rex-fixture" <<'SH'
#!/bin/bash
printf 'rex %s\n' "$*" >> "$CASE/log"
[[ -z ${REX_SERVER:-}${REX_CLIENT:-}${REX_SESSION:-}${REX_BLOCK:-} ]] || exit 90
case "$*" in
    version)
        [[ ${BROKEN:-0} == 0 ]] || exit 1
        if [[ ${WRONG:-0} == 1 ]]; then echo 'Rex Perl automation'; else
            printf 'rex 1.0.1\napi: revision 31 (supports 0 to 31)\n'
        fi ;;
    'server install')
        [[ ${SERVICE_FAIL:-0} == 0 ]] || exit 1
        [[ ${NO_LINGER:-0} == 0 ]] && touch "$CASE/linger"
        touch "$CASE/enabled" "$CASE/active" ;;
    'skill setup')
        printf '%s\n' "$PI_CODING_AGENT_DIR" > "$CASE/pi-dir"
        [[ ${SKILL_FAIL:-0} == 0 ]] || exit 1 ;;
    *) exit 91 ;;
esac
SH
cat > "$T/bin/curl" <<'SH'
#!/bin/bash
set -e
printf 'curl %s\n' "$*" >> "$CASE/log"
[[ " $* " == *' https://pkgs.superlogical.com/rex/install.sh '* ]] || exit 92
while (($#)); do
    if [[ $1 == -o ]]; then out=$2; break; fi
    shift
done
printf '%s\n' "$out" > "$CASE/download"
cat > "$out" <<'INSTALL'
#!/bin/sh
set -e
printf 'installer %s\n' "$*" >> "$CASE/log"
[ "${INSTALL_FAIL:-0}" = 0 ] || exit 1
mkdir -p "$HOME/.local/bin"
cp "$FIXTURES/rex-fixture" "$HOME/.local/bin/rex"
# Official --user installation also configures systemd when it is running.
if [ "$SYSTEMD" = 1 ]; then "$HOME/.local/bin/rex" server install; fi
INSTALL
[[ ${DOWNLOAD_FAIL:-0} == 0 ]] || exit 1
[[ ${BAD_SCRIPT:-0} == 0 ]] || echo 'if ???' >> "$out"
SH
cat > "$T/bin/systemctl" <<'SH'
#!/bin/bash
printf 'systemctl %s\n' "$*" >> "$CASE/log"
case "$*" in
    '--user show-environment') [[ ${BUS_FAIL:-0} == 0 ]] ;;
    '--user is-enabled --quiet rex.socket') [[ -f $CASE/enabled ]] ;;
    '--user is-active --quiet rex.socket') [[ -f $CASE/active ]] ;;
    *) exit 93 ;;
esac
SH
cat > "$T/bin/loginctl" <<'SH'
#!/bin/bash
if [[ -f $CASE/linger ]]; then echo yes; else echo no; fi
SH
cat > "$T/bin/id" <<'SH'
#!/bin/bash
case $1 in -u) echo "${TEST_UID:-1000}" ;; -un) echo fixture ;; *) exit 94 ;; esac
SH
cat > "$T/bin/uname" <<'SH'
#!/bin/bash
echo "${TEST_OS:-Linux}"
SH
chmod +x "$T/bin/"{rex-fixture,curl,systemctl,loginctl,id,uname}

new_case() {
    CASE="$T/$1"
    mkdir -p "$CASE/home" "$CASE/tmp"
    : > "$CASE/log"
}
installed() { mkdir -p "$CASE/home/.local/bin"; cp "$T/bin/rex-fixture" "$CASE/home/.local/bin/rex"; }
healthy() { touch "$CASE/enabled" "$CASE/active" "$CASE/linger"; }
run_setup() {
    # shellcheck disable=SC2016 # evaluated by the isolated child shell
    env -i HOME="$CASE/home" TMPDIR="$CASE/tmp" PATH="$T/bin" \
        CASE="$CASE" FIXTURES="$T/bin" REPO="$REPO" SYSTEMD=1 \
        REX_SERVER=ssh://wrong-host REX_BLOCK=wrong REX_SESSION=wrong REX_CLIENT=wrong \
        "$@" bash -c 'source "$REPO/common/rex-setup.sh"
            rex_systemd_booted() { [[ $SYSTEMD == 1 ]]; }
            rex_setup_main ${SKIP_INSTALL:+--skip-install}' > "$CASE/output" 2>&1
}
fail() { echo "rex-setup: $*" >&2; cat "$CASE/output" >&2; exit 1; }
has() { grep -qF -- "$1" "$CASE/log" || fail "missing call: $1"; }
lacks() { if grep -qF -- "$1" "$CASE/log"; then fail "unexpected call: $1"; fi; }
expect_failure() { if run_setup "$@"; then fail 'expected failure'; fi; }
clean_download() { [[ ! -e $(cat "$CASE/download") ]] || fail 'installer temp file leaked'; }

new_case fresh
run_setup || fail 'fresh installation failed'
has 'installer --user --channel stable'
has 'rex skill setup'
[[ $(grep -c 'rex server install' "$CASE/log") == 1 ]] || fail 'duplicated service install'
[[ $(cat "$CASE/pi-dir") == "$CASE/home/.config/pi/agent" ]] || fail 'wrong default Pi directory'
clean_download
: > "$CASE/log"
run_setup || fail 'rerun failed'
lacks curl; lacks 'server install'; has 'skill setup'

for fault in DOWNLOAD_FAIL INSTALL_FAIL BAD_SCRIPT; do
    new_case "$fault"
    expect_failure "$fault=1"
    lacks 'rex skill setup'
    [[ $fault == INSTALL_FAIL ]] || lacks installer
    clean_download
done
for fault in BROKEN WRONG; do
    new_case "$fault"; installed
    expect_failure "$fault=1"
    lacks curl; lacks 'server install'; lacks 'skill setup'
done
for fault in BUS_FAIL SERVICE_FAIL NO_LINGER; do
    new_case "$fault"; installed
    expect_failure "$fault=1"
    lacks curl; lacks 'skill setup'
done
new_case skill-conflict; installed; healthy
expect_failure SKILL_FAIL=1
lacks curl; lacks 'server install'; has 'skill setup'
new_case repair; installed
run_setup || fail 'service repair failed'
has 'rex server install'; has 'rex skill setup'; lacks curl
new_case inactive; installed; healthy; rm "$CASE/active"
run_setup || fail 'inactive service repair failed'
has 'rex server install'
new_case ondemand
run_setup SYSTEMD=0 || fail 'non-systemd installation failed'
has 'installer --user --channel stable'; has 'rex skill setup'
lacks systemctl; lacks 'server install'
grep -q 'on demand' "$CASE/output" || fail 'missing on-demand notice'
new_case skip-missing
run_setup SKIP_INSTALL=1 || fail 'skip missing failed'
[[ ! -s $CASE/log ]] || fail 'skip-install ran installation commands'
grep -q 'installation skipped' "$CASE/output" || fail 'missing skip notice'
new_case skip-existing; installed; healthy
run_setup SKIP_INSTALL=1 XDG_CONFIG_HOME="$CASE/xdg" || fail 'skip existing failed'
lacks curl; has 'skill setup'
[[ $(cat "$CASE/pi-dir") == "$CASE/xdg/pi/agent" ]] || fail 'ignored XDG config directory'
run_setup PI_CODING_AGENT_DIR="$CASE/custom-pi" || fail 'custom Pi failed'
[[ $(cat "$CASE/pi-dir") == "$CASE/custom-pi" ]] || fail 'overrode custom Pi directory'
for fault in TEST_UID=0 TEST_OS=Darwin; do
    new_case "$fault"
    expect_failure "$fault"
    [[ ! -s $CASE/log ]] || fail 'unsupported account/platform caused changes'
done

# Exercise the real bootstrap's sparse-checkout recovery, stopping at packages.
new_case sparse
mkdir -p "$CASE/source/common/stow/shell/.config/shell" "$CASE/source/common/stow/rex" "$CASE/source/remote"
cp "$REPO/bootstrap.sh" "$CASE/source/"
cp "$REPO/common/stow/shell/.config/shell/target.sh" "$CASE/source/common/stow/shell/.config/shell/"
echo fixture > "$CASE/source/common/stow/rex/fixture"
cat > "$CASE/source/remote/setup.sh" <<'SH'
OWNS_HOME=false
STOW_ONLY=(shell)
target_packages() {
    [[ -f common/stow/rex/fixture ]] || exit 95
    [[ " ${STOW_ONLY[*]} " == *' rex '* ]] || exit 96
    exit 0
}
SH
git -C "$CASE/source" init -q
git -C "$CASE/source" add .
git -C "$CASE/source" -c core.hooksPath=/dev/null -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm fixture
git clone -q --no-checkout "$CASE/source" "$CASE/checkout"
git -C "$CASE/checkout" sparse-checkout init --cone
git -C "$CASE/checkout" sparse-checkout set remote common/stow/shell
git -C "$CASE/checkout" checkout -q
[[ ! -d $CASE/checkout/common/stow/rex ]] || fail 'fixture was not sparse'
env -i HOME="$CASE/home" PATH=/usr/bin:/bin ZFILES_REX=1 \
    bash "$CASE/checkout/bootstrap.sh" --remote > "$CASE/output" 2>&1 || fail 'sparse bootstrap recovery failed'
[[ -f $CASE/checkout/common/stow/rex/fixture ]] || fail 'Rex package not restored'

# Invalid remote opt-in must fail before cloning or changing an existing checkout.
new_case remote-invalid
if env -i HOME="$CASE/home" PATH=/usr/bin:/bin ZFILES_REX=typo \
    sh "$REPO/remote/install.sh" > "$CASE/output" 2>&1; then fail 'invalid remote option accepted'; fi
grep -q 'ZFILES_REX must be' "$CASE/output" || fail 'wrong remote validation error'
[[ ! -e $CASE/home/.zfiles ]] || fail 'invalid remote option created checkout'

echo 'rex-setup: installer, rerun, service, failure and environment checks passed'
