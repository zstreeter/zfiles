# Rex setup and migration

Rex is the intended replacement for the terminal/multiplexer layer. Remove the
old tools only after their zfiles capabilities work in Rex. This is a tracked
TODO list, not a scheduled update or an automatic uninstall.

## Verified baseline — 2026-12-11

- [x] Install stable Rex 1.0.1 on the personal Linux development host, using the
  official per-user installer and its release checksum verification.
- [x] Enable the personal `rex.socket` systemd unit and account lingering.
- [x] Start the server and confirm that its listeners are local Unix sockets.
- [x] Verify both SSH access and `rex -S ssh://… ls --json` over Tailscale.
- [x] Create a `zfiles` Rex session with a shell in the repository.
- [x] Confirm the Rex iPhone app can open the `zfiles` shell (user verified).
- [x] Install Rex skills for Claude, Codex, OpenCode and Pi; install supported
  Claude/Codex hooks, preserve existing hooks/settings, and run `agent-skills`.
- [x] Add Rex-aware Neovim shell/Lazygit pane shortcuts and enable its remote
  clipboard provider inside Rex; pass the Neovim smoke tests.
- [x] In a temporary live Rex session, verify that Neovim creates both pane
  types and configures its clipboard provider; remove the test session.
- [x] Implement the local Linux/WSL Sidekick backend, including agent discovery,
  startup, focus, input, process replacement checks and scrollback capture.
- [x] Add a portable Rex Stow package with pane shortcuts and Yazi, mail and
  scrollback actions. Validate with the installed Rex parser and iOS action list.
- [x] Pass offline backend/action/helper tests and installed-Sidekick smoke tests;
  exercise backend operations and action layout requests in a disposable Rex
  session with a harmless echo agent. Real phone interaction remains manual.
- [ ] Approve the newly installed Rex hook through `/hooks` in Codex.
- [ ] Validate iPhone reconnection, workspace navigation, keyboard input,
  clipboard, and image/PDF previews with the actual app.

The current tailnet inventory has one Linux host and one iPhone. The host runs
the server; the phone runs the client. No other server devices were available
to configure. Names, addresses, account identifiers, and machine state stay
outside this public repository.

The [official installation page](https://www.superlogical.com/rex/docs/installation)
confirms Linux server availability and says the official Linux desktop client
is not available yet. Ghostty cannot display Rex sessions through a terminal
attachment: `rex attach` was removed, as recorded in the
[changelog](https://www.superlogical.com/rex/changelog). Keep Ghostty/Herdr for
the existing desktop workflow until the desktop gates below pass. Running Rex
CLI commands in Ghostty manages sessions; it does not display their terminals.

## Reproducible setup by target

Bootstrap uses [common/rex-setup.sh](../common/rex-setup.sh) after installing
agent tools and before linking their skills. The existing common Stow pass
supplies the Rex configuration and scrollback helper.

| zfiles target | Rex setup | Server lifetime |
| --- | --- | --- |
| Omarchy / plain Linux | Enabled by default | Personal systemd socket with lingering; SSH starts it on demand without systemd |
| WSL | Enabled inside the Linux distribution | Same setup, while the WSL instance is running |
| Remote Linux | Explicit `ZFILES_REX=1` opt-in | Same personal server; enable only where persistent user services are permitted |
| Native Windows | Separate manual setup below | Windows service or sign-in startup |
| iPhone | Install the Rex client manually | Connects to a host; does not run its server |

Run `./bootstrap.sh --plan` to inspect `SETUP_REX` and selected Stow packages
without changing anything. `ZFILES_REX=0 ./bootstrap.sh` skips binary, service
and skill setup; it does not uninstall an existing server or remove the common
configuration. `ZFILES_SKIP_PKG=1` skips installing a missing Rex binary and
prints a notice, but still configures an existing installation.

For a remote checkout, use `ZFILES_REX=1 ./bootstrap.sh --remote`, or prefix the
remote installer with that environment setting:

```sh
curl -fsSL https://raw.githubusercontent.com/zstreeter/zfiles/main/remote/install.sh | ZFILES_REX=1 sh
```

Use `ZFILES_REX=1 zfiles-update` on subsequent remote updates, or export the
setting in that host's private shell environment. Older sparse checkouts gain
the Rex package when enabled. Opting out later leaves the installed server
running; it only stops bootstrap from managing it. Already-stowed Rex
configuration and helpers continue receiving normal dotfile updates.

The helper installs a missing binary from the official stable `--user` installer.
Existing installations are checked and retained, including their release channel.
On systemd hosts it checks the socket and lingering, invoking Rex's own service
installer when needed. Unavailable user managers, failed downloads/installations,
and agent-setting conflicts fail setup visibly. It never uses `--force` for skills.
Without systemd it skips service registration and reports on-demand startup.

This follows the [official Linux installation instructions](https://www.superlogical.com/rex/docs/linux/installation).
Bootstrap does not upgrade an existing binary, restart its running server, enroll
devices in Tailscale, or change SSH authentication. Enroll each host separately
using the [Tailscale instructions](../README.md#personal-devices-over-tailscale).

### WSL availability

Enable systemd in the distribution if you want the systemd setup; otherwise Rex
uses on-demand startup. Microsoft documents that systemd services
[do not keep a WSL instance alive](https://learn.microsoft.com/windows/wsl/systemd).
Lingering therefore does not make a stopped distribution reachable. Before relying
on unattended phone access, verify SSH reaches the distribution running Rex, and
test reconnecting after closing Windows terminals and after a Windows reboot.
Connecting to the Windows SSH service targets Windows, not automatically WSL.
Bootstrap does not add a Windows task to keep WSL running.

### Native Windows (separate from WSL)

There is no native Windows bootstrap target. To run a Windows Rex server, follow
the [official Windows installer](https://www.superlogical.com/rex/docs/windows/installation):
add the source in an administrator terminal, then install the stable MSI:

```powershell
winget source add --name rex --arg https://pkgs.superlogical.com/rex/winget --type Microsoft.Rest --explicit
winget install Superlogical.RexServer --source rex --installer-type msi
```

Open a new terminal after installation. Choose one startup method:

- `rex server install --user`: starts at sign-in and ends at sign-out.
- `rex server install`: boot service, requiring administrator rights and an
  interactive Windows-account password prompt. Keep credentials out of scripts.

Run `rex skill setup` for Windows-native agents. Configure OpenSSH and the phone's
public key as described in [Running on Windows](https://www.superlogical.com/rex/docs/windows/running),
then connect to that Windows host over Tailscale. These are separate sessions from
the WSL server. The Linux Stow helpers and Neovim process-discovery backend are not
installed or validated for native Windows.

### Manual Linux installation and upgrades

First enroll the host in Tailscale using the
[device setup instructions](../README.md#personal-devices-over-tailscale).
For installation without bootstrap, run the official installer as the account
that will own the sessions:

```sh
curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh -s -- --user --channel stable
rex version
rex server status
systemctl --user is-enabled rex.socket
loginctl show-user "$(id -un)" -p Linger
```

The installer puts `rex` and `rex-open` in `$HOME/.local/bin`. On Linux with
systemd it invokes `rex server install`, which creates the user service/socket
and enables lingering. If setup stopped after installing the binary, finish
with `rex server install`. Check that the socket is enabled and `Linger=yes`.
See [Installing on Linux](https://www.superlogical.com/rex/docs/linux/installation).

Repeat the installer explicitly to update a per-user binary. Before restarting
a running server, save work and review
[Rex upgrade behavior](https://www.superlogical.com/rex/docs/linux/upgrading).
Do not treat layout restoration as a guarantee that every process resumes.

Use the existing SSH endpoint over Tailscale. The current personal server needs
no additional TCP listener, Tailscale Serve mapping, built-in Tailscale device,
or router port forward. This follows Rex's recommended
[SSH remote access](https://www.superlogical.com/rex/docs/linux/remote-access).
Keep ordinary OpenSSH on sandbox hosts that enforce forced commands through
`authorized_keys`; enabling Tailscale SSH there would bypass that mechanism.

## Connect the iPhone

1. Install [Rex for iPhone](https://apps.apple.com/us/app/rex-by-superlogical/id6813649254)
   (iOS 26 or later).
2. In the Tailscale app, connect to the same personal tailnet as the host.
3. In **Rex**, choose **Add Rex Server Manually**. In **Server Address**, enter
   `ssh://USER@HOST`, replacing `USER` with the host's Linux login name and
   `HOST` with its Tailscale DNS name. Keep the `ssh://` prefix. This address is
   entered in Rex, not in the Tailscale app.
4. Connect, complete any requested Tailscale browser verification, and open a
   Rex session. Existing Herdr workspaces are separate and will not appear.

Find the username with `id -un` on the host. Find the Tailscale DNS name in the
Tailscale app or admin device list; `tailscale status` and `tailscale ip -4` also
help identify the machine. `ssh://USER@TAILSCALE_IP` is another address form.
For ordinary OpenSSH instead of Tailscale SSH, configure an SSH key through
Rex's **Settings → Remote Hosts → SSH Key** and authorize its public key on the
host. See [iOS settings](https://www.superlogical.com/rex/docs/reference/ios-settings).

The host must stay awake and online. Lingering keeps services alive after
logout; it does not prevent suspend or unlock an encrypted disk after reboot.

## Start work in Rex

From a project's directory on the host:

```sh
rex new project --cwd "$PWD" --window Shell
rex ls
rex run -s project --cwd "$PWD" --label Files -- yazi
rex run -s project --cwd "$PWD" --label Editor -- nvim
```

Choose a distinct session label for each project. These commands start new
shells/programs; they do not transfer running Herdr processes. Resume an agent
using its own saved conversation only after checking that the old process is
no longer working on the same task. Start project servers once, not once per
client. Reference: [Rex CLI](https://www.superlogical.com/rex/docs/reference/cli).

### Agent integration

The current host has Rex's skills installed for Claude, Codex, OpenCode and Pi,
plus the startup hooks supported by Claude and Codex. Existing settings and
hook entries were checked after installation and preserved. The original
settings backup is local under `$XDG_STATE_HOME/zfiles/rex-agent-backup-*`
(default `$HOME/.local/state/zfiles/`). OpenCode and Pi received the skill;
Rex's installer reports no command-hook support for those agents.

Bootstrap runs `rex skill setup` automatically when Rex setup is enabled. For
manual setup, or after adding an agent between bootstrap runs:

```sh
rex skill setup --dry-run
rex skill setup
agent-skills
rex skill status
```

`agent-skills` is zfiles' existing linker, which also exposes the shared Rex
skill to configured Codex and Antigravity skill directories. Rex's installer
requires a separate hook approval through `/hooks` in Codex. Start a new agent
session inside a Rex terminal after installation/approval to use its context.
Automatic session renaming is off on the current host; bootstrap preserves an
existing choice. The installer is safe to run again; keep
generated hooks and machine-local settings outside tracked dotfiles and
inspect symlink destinations before installation.

### Neovim during the transition

Start a new Neovim process in Rex to pick up the updated configuration.
`Ctrl+/` (or `Ctrl+_`) opens a shell beside the editor; `<leader>gg` opens
Lazygit. Both use the editor's Rex block and working directory. Existing
Herdr shortcuts keep working. Sidekick now discovers and controls agents in
real Rex panes on the editor's local Linux/WSL server and current Rex session.
`<leader>ai` starts/focuses Pi, `<leader>as` selects an agent (or sends a visual
selection), and `<leader>af` sends file context. Each attachment identifies both
the block and agent PID; restarting an agent requires a fresh attachment.

For the Rex backend, launch Neovim directly in a Rex shell. If Herdr runs inside
Rex, Neovim keeps using Herdr. tmux/Zellij markers retain Sidekick's existing
backend and disable the zfiles pane shortcuts. Inverse/ambiguous nesting is not
inferred from environment variables; use a clean shell. A missing Rex binary
or stale block produces an error instead of targeting a different terminal.

Startup waits up to three seconds for the configured Sidekick process predicate
(plus bounded transport latency). On timeout, inspect the created pane before
retrying: it may still be starting. Input requires the same agent PID to own the
foreground. Suspended agents and foreground subprocesses cannot receive pending
prompts; retry when the agent returns. Checks cannot eliminate a process exit
between inspection and the server's write. Custom tools need an accurate
`is_proc` predicate. Only explicitly configured `tool.env` overrides are passed;
Rex persists these with the terminal, so they must not contain secrets.
Native Windows process discovery and desktop navigation remain unverified.

Copies use the existing OSC 52 provider in Rex, including sessions with no SSH
environment variables. Verify the actual iPhone clipboard with Rex foregrounded
and the terminal focused. For pasting phone text, use the app's Paste action;
Neovim still prefers the host's Wayland clipboard when it is available.

### Rex shortcuts and touch actions

The shared package is installed by the normal common Stow pass. To install it
alone from the repository root (inspect conflicts rather than overwriting):

```sh
stow --no-folding --dir=common/stow --target="$HOME" rex
rex config check
rex config reload
```

This adds `~/.config/rex/init.lua` and `~/.local/bin/rex-scrollback`. It does not
install the Rex binary or configure credentials, hosts, Tailscale or SSH. Config
reload preserves running sessions. On iPhone, actions come from the connected
session server; future desktop clients also need the config installed locally.

With a hardware keyboard, press Ctrl+A, release it, then:

| Key | Action |
| --- | --- |
| `v` / `s` | Split right / down |
| `h j k l` | Focus left / down / up / right |
| `x` / `f` | Close / zoom pane |
| `r`, then `h j k l` | Resize one step; repeat the whole sequence for another step |
| `y` / `m` | Open Yazi / Himalaya mail in a pane |
| `u` or Space | Open searchable scrollback in a Neovim tab |
| Ctrl+A again | Send Ctrl+A through to the terminal (including nested Herdr) |

On touch, use the Rex command palette: **Zfiles: Files (Yazi)**,
**Zfiles: Mail**, or **Zfiles: Search Scrollback**. These preserve the selected
terminal's directory and reject blocks hosted on a different machine from the
session. Yazi, `himalaya-tui`, and Neovim must already be installed on that host.
Lazygit is an existing optional Neovim shortcut, not a Rex dependency.

Scrollback uses Neovim search/selection (`/`, `v`, `y`, `:q`), rather than a
persistent Rex copy mode. It captures the explicit source pane, uses a private
temporary file, disables modelines/swap/undo/ShaDa persistence, and removes the
capture when the editor exits. A full-screen application's alternate screen
usually supplies only its visible screen. iPhone yanking/paste and hardware
keyboard behavior still require a device check.

Run `bash tests/rex.sh` for offline backend/action/helper tests and
`bash common/nvim/tests/smoke.sh` for the installed Sidekick integration. The
first is also run by `tests/unit.sh` and `common/githooks/check`; missing optional
Lua/Neovim executables produce explicit skip messages. Live checks use isolated
sessions and harmless stand-ins for mail/agent commands, not real accounts.

## TODO: capability parity before removal

Each row needs an actual workflow check. A Linux client release alone does not
complete the migration. WSL remains a supported zfiles target even though it
is not in the current tailnet inventory.

| Done | Capability and acceptance check | Current implementation to migrate |
| --- | --- | --- |
| [ ] | Linux desktop: create, select, split, resize, zoom, rename, reorder and close sessions/tabs/panes; reconnect to exactly the same work from iPhone. | Herdr config in `common/stow/herdr/`; Ghostty and Omarchy's terminal selection. |
| [ ] | Neovim: Rex shell/Lazygit and Sidekick backend are implemented and tested on Linux; verify actual agent/phone workflows and WSL before full cutover. | `common/nvim/lua/config/{herdr,rex}.lua`, `keymaps.lua`, `lua/plugins/ai/sidekick.lua`. |
| [ ] | Omarchy navigation: Super+hjkl moves through Neovim splits, Rex panes, then Hyprland windows; it also works when there is no pane in that direction. | `omarchy/config/hypr/bindings.lua`; `omarchy/stow/hypr/.config/hypr/scripts/herdr-nav`. |
| [ ] | WSL navigation and launching: Caps+hjkl preserves split/pane/window behavior; terminal launch enters the intended WSL distro and directory. | `common/stow/herdr/.local/bin/herdr-navd`, its user service, `wsl/setup.sh`, `wsl/windows/autohotkey/caps.ahk`, `glazewm/config.yaml`, `wezterm/wezterm.lua`, `install.ps1`. |
| [ ] | Terminal behavior: prefix workflows, Escape/Ctrl/Alt input, copy mode, searchable scrollback, cursor, fonts, colors, transparency, resizing and desktop/phone handoff. | Herdr `config.toml` and `herdr-scrollback`; Ghostty's local config and Omarchy theme rendering; WezTerm config. |
| [ ] | Previews: Yazi images and PDF pages render locally and through a remote SSH pane; Neovim image rendering works without Herdr's terminal-environment workaround. Test on Linux desktop and iPhone. | Herdr kitty graphics setting; `IMAGE_ENV` in the Neovim adapter; Yazi and Neovim image integrations. |
| [ ] | Clipboard and opening: copy/paste across phone, laptop, SSH and Neovim; `rex open` opens remote documents/URLs on the intended client; downloads land where expected. | `common/nvim/lua/config/remote_clipboard.lua`, shell/desktop openers, Yazi integrations. |
| [ ] | Agents: Codex, Claude, Pi and OpenCode can work in Rex; verify context, status/notifications and supported resume behavior separately for each agent. | `common/setup.sh` Herdr integration installer; generated agent hooks/plugins; Pi settings and Sidekick. |
| [ ] | Daily tools: Yazi, Lazygit, email, build/test terminals and development servers launch in the right session; remote web development/auth callbacks work on the phone. | Herdr custom commands; Himalaya launchers; `xdg-terminal-exec` callers; project commands. |
| [ ] | Remote servers: root-less bash/Yazi/Neovim bootstrap still works; choose explicitly whether each host gets Rex or remains an SSH pane. | `remote/install.sh`, `remote/setup.sh`, `remote/stow.txt`; shared shell environment. |
| [ ] | Sandboxed jobs: retain restricted credentials, forced commands, namespace isolation, durable job exit status/logs, reconnect and teardown. Replace the job backend before removing its tmux dependency. | `common/stow/sandbox/`, especially `agent-job`, `agent-sandbox`, `agent-jail`, and their tests. |
| [ ] | Reliability: disconnect/reconnect, logout, sleep/wake, reboot, upgrade and interrupted-job recovery behave as documented. Distinguish surviving processes from restarted/resumed programs. | Rex systemd units, session restore, agent resume support and host power settings. |
| [ ] | Repeatability: clean Omarchy, plain Linux and WSL installs reproduce the chosen Rex setup; private state stays local. | `bootstrap.sh`, target setup/package lists, `common/setup.sh`, shell `env.sh` and `.zshrc`, installation docs. |

## TODO: final cutover and cleanup

- [ ] Complete the applicable parity rows above and record results, versions,
  and any deliberately retained dependencies here.
- [x] Prepare and test the transitional Rex configuration and Neovim adapter.
- [ ] Migrate each project directory and layout, including projects maintained
  outside zfiles; complete the desktop, device and platform gates above.
- [ ] Save or finish existing work, resume supported agent conversations, and
  stop old project processes only after their replacements have been checked.
- [ ] Switch desktop defaults and launchers to Rex on each supported platform.
- [ ] Remove `common/stow/herdr/`, Herdr installation/integration steps and
  navigation code once their replacements are in use. Disable obsolete user
  services and remove generated Herdr hooks through supported uninstall paths.
- [ ] Remove obsolete Ghostty/WezTerm preferences, environment selection and
  launcher entries, then uninstall unneeded desktop terminal packages. Respect
  Omarchy-owned dependencies and keep unrelated desktop/window-manager behavior.
- [ ] Retire the Rootshell connection profile once the Rex iPhone workflow
  passes. Phone app/profile removal is a manual device action.
- [ ] Remove tmux only after the sandbox job backend has an equivalent tested
  replacement; it currently serves a different purpose from desktop tabs.
- [ ] Update `tests/unit.sh`, `tests/e2e.sh`, Neovim smoke tests, `README.md`,
  `common/nvim/README.md`, `common/nvim/CLAUDE.md`, `wsl/INSTALL.md`, and
  `wsl/windows/PARITY.md`. Preserve historical research with clear context.
- [ ] Search tracked files and live user configuration for stale terminal
  references, run repository checks, and verify a fresh bootstrap does not
  reinstall retired tools. Keep a documented rollback until cutover is proven.

Store only portable configuration and procedures here. Do not commit generated
systemd files containing account paths, Rex session databases, host inventories,
SSH keys, Tailscale state, phone profiles, or project-specific private paths.
