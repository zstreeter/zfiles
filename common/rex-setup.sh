#!/usr/bin/env bash
# Account-local Rex setup. The official installer owns binaries and service files.
set -euo pipefail

rex_setup_error() { printf 'Rex setup: %s\n' "$*" >&2; exit 1; }
rex_systemd_booted() { [[ -d /run/systemd/system ]]; }

rex_service_ready() {
    systemctl --user is-enabled --quiet rex.socket &&
        systemctl --user is-active --quiet rex.socket &&
        [[ $(loginctl show-user "$(id -un)" -p Linger --value) == yes ]]
}

rex_check_binary() {
    local version
    version=$(rex version) || rex_setup_error "'rex version' failed; inspect the existing installation."
    # Debian also has an unrelated Perl automation tool named rex.
    [[ $version == rex\ * && $version == *$'\napi: revision '* ]] ||
        rex_setup_error "The rex command is not the expected Superlogical CLI; resolve the PATH conflict."
}

rex_setup_main() {
    local skip_install=false
    case ${1:-} in
        '') ;;
        --skip-install) skip_install=true ;;
        *) rex_setup_error "Usage: common/rex-setup.sh [--skip-install]" ;;
    esac
    (($# <= 1)) || rex_setup_error "Too many arguments."
    [[ $(uname -s) == Linux ]] || rex_setup_error "This helper is for Linux, including WSL. See docs/rex-migration.md for Windows."
    [[ $(id -u) != 0 ]] || rex_setup_error "Run as the account that owns your sessions, without sudo."
    export PATH="$HOME/.local/bin:$PATH"
    # A bootstrap launched inside Rex must configure this account's local server.
    unset REX_SERVER REX_CLIENT REX_SESSION REX_BLOCK
    export PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/pi/agent}"

    if ! command -v rex >/dev/null; then
        if $skip_install; then
            echo 'Rex setup: binary missing; installation skipped (ZFILES_SKIP_PKG).'
            return
        fi
        # Download completely before executing; a failed transfer must never run.
        local installer
        installer=$(mktemp)
        trap 'rm -f -- "$installer"' EXIT
        curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
            --connect-timeout 20 --max-time 180 \
            https://pkgs.superlogical.com/rex/install.sh -o "$installer" ||
            rex_setup_error "Could not download the official installer."
        sh -n "$installer" || rex_setup_error "Downloaded installer does not parse."
        sh "$installer" --user --channel stable ||
            rex_setup_error "Official installer failed; inspect its output before retrying."
        rm -f -- "$installer"
        trap - EXIT
        hash -r
    fi
    rex_check_binary

    if rex_systemd_booted; then
        # Do not mistake an unavailable user bus for a host without systemd.
        systemctl --user show-environment >/dev/null ||
            rex_setup_error "Cannot reach the systemd user manager; retry from a normal login session."
        if ! rex_service_ready; then
            rex server install || rex_setup_error "Could not configure the personal systemd server."
            rex_service_ready || rex_setup_error "rex.socket must be enabled and active, with Linger=yes."
        fi
    else
        echo 'Rex setup: no running systemd; SSH connections start the server on demand.'
    fi

    # Preserve existing hooks and session-naming preferences; conflicts need review.
    rex skill setup || rex_setup_error "Agent setup failed; resolve the reported conflict without --force."
    echo 'Rex setup complete. Codex may still require Rex hook approval through /hooks.'
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    rex_setup_main "$@"
fi
