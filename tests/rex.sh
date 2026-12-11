#!/usr/bin/env bash
# Offline Rex tests. No server, agent credentials or live sessions are used.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/bin" "$scratch/tmp" "$scratch/home"
export NVIM_LOG_FILE="$scratch/nvim.log"
if command -v nvim >/dev/null; then
    nvim_bin=$(command -v nvim)
    # The unit fixture must not depend on optional Rex/Herdr/agent binaries.
    env PATH="$scratch/bin" "$nvim_bin" --headless -u NONE -i NONE -l common/nvim/tests/rex.lua
else
    echo 'rex backend: SKIPPED (nvim unavailable)' >&2
fi
if command -v lua >/dev/null; then
    lua tests/rex-config.lua
elif command -v nvim >/dev/null; then
    nvim --headless -u NONE -i NONE -l tests/rex-config.lua
else
    echo 'rex config: SKIPPED (lua/nvim unavailable)' >&2
fi
cat > "$scratch/bin/rex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TEST_RECORD/rex-args"
printf 'first line\nlast line\n'
exit "${TEST_CAPTURE_STATUS:-0}"
EOF
cat > "$scratch/bin/nvim" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TEST_RECORD/nvim-args"
printf '%s' "$ZFILES_SCROLLBACK_FILE" > "$TEST_RECORD/capture-path"
cat "$ZFILES_SCROLLBACK_FILE" > "$TEST_RECORD/content"
stat -c '%a' "$ZFILES_SCROLLBACK_FILE" > "$TEST_RECORD/mode"
if [[ ${TEST_SIGNAL:-} ]]; then kill -s "$TEST_SIGNAL" "$PPID"; fi
exit "${TEST_EDITOR_STATUS:-0}"
EOF
chmod +x "$scratch/bin/rex" "$scratch/bin/nvim"
block=block:00000000-0000-0000-0000-000000000001
session=session:00000000-0000-0000-0000-000000000002
helper=$repo/common/stow/rex/.local/bin/rex-scrollback
run() {
    env -i HOME="$scratch/home" TMPDIR="$scratch/tmp" PATH="$scratch/bin:/usr/bin:/bin" \
        TEST_RECORD="$scratch" "$@"
}
clean() { ! compgen -G "$scratch/tmp/rex-scrollback.*" >/dev/null || { echo 'rex: temporary capture leaked' >&2; exit 1; }; }
status() {
    local expected=$1 result=0
    shift
    run "$@" || result=$?
    [[ $result == "$expected" ]] || { echo "rex: expected status $expected, got $result" >&2; exit 1; }
    clean
}
status 0 "$helper" "$block" "$session"
grep -Fxq "$block" "$scratch/rex-args"
grep -Fxq "$session" "$scratch/rex-args"
grep -Fxq 'last line' "$scratch/content"
[[ $(cat "$scratch/mode") == 600 ]]
grep -Fxq 'set nomodeline noswapfile noundofile' "$scratch/nvim-args"
# shellcheck disable=SC2016 # Assert the literal Vim expression.
grep -Fxq 'execute "noautocmd edit " . fnameescape($ZFILES_SCROLLBACK_FILE)' "$scratch/nvim-args"
grep -Fxq 'NONE' "$scratch/nvim-args"
grep -Fxq -- '-R' "$scratch/nvim-args"
grep -Fxq -- '-n' "$scratch/nvim-args"
rm "$scratch/nvim-args"
status 9 env TEST_CAPTURE_STATUS=9 "$helper" "$block" "$session"
[[ ! -e $scratch/nvim-args ]] # failed capture must never open partial content
status 7 env TEST_EDITOR_STATUS=7 "$helper" "$block" "$session"
status 143 env TEST_SIGNAL=TERM "$helper" "$block" "$session"
status 129 env TEST_SIGNAL=HUP "$helper" "$block" "$session"
status 2 "$helper" 2>/dev/null
status 2 "$helper" "$block" 2>/dev/null
status 2 "$helper" "$block" "$session" extra 2>/dev/null
status 2 "$helper" 'block:partial' "$session" 2>/dev/null
status 2 "$helper" "$block" 'session:partial' 2>/dev/null
if command -v nvim >/dev/null; then
    # Exercise real Neovim: a modeline in captured output must not change options.
    real_nvim=$(command -v nvim)
    cat > "$scratch/bin/rex" <<'EOF'
#!/bin/sh
printf 'first line\n# vim: set ts=13:\n'
EOF
    cat > "$scratch/bin/nvim" <<'EOF'
#!/bin/sh
exec "$TEST_NVIM" --headless "$@" \
    -c 'lua if vim.bo.tabstop == 13 or vim.bo.undofile or vim.bo.swapfile or vim.bo.modeline or vim.bo.buftype ~= "nofile" or vim.api.nvim_buf_get_lines(0,0,1,false)[1] ~= "first line" then vim.cmd("cquit 1") end' \
    -c 'qa!'
EOF
    status 0 env TEST_NVIM="$real_nvim" NVIM_LOG_FILE="$scratch/nvim.log" "$helper" "$block" "$session"
fi
echo 'rex scrollback: success, failures, signals, cleanup and editor safety passed'
