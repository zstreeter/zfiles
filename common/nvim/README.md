# nvim

Personal Neovim config. Lazy.nvim + Lua, modular layout under `lua/`.
Originally seeded from [Launch.nvim](https://github.com/LunarVim/Launch.nvim);
diverged substantially since.

## Install

Part of zfiles: `bootstrap.sh` links `~/.config/nvim` to this directory on every
target. By hand: `ln -sn ~/path/to/zfiles/common/nvim ~/.config/nvim`, then `nvim`
(lazy.nvim bootstraps and installs plugins on first run).

On Omarchy Quattro, the zfiles bootstrap links `lua/plugins/theme.lua` to the
active generated theme. Elsewhere this config uses Catppuccin as its fallback.

External tools the config relies on (install via your package manager):
`ripgrep`, `fd`, `node` (LSP servers), and the AI CLIs you actually use
(`claude`, `opencode`, `pi`).

## Layout

```
init.lua                      # entry point — loads config/* in order
lua/config/
  options.lua                 # vim.opt — tabs, search, UI
  keymaps.lua                 # global keymaps + leader setup
  autocommands.lua            # autocmds (yank highlight, trim, etc.)
  lazy.lua                    # lazy.nvim bootstrap + spec imports
  colorscheme.lua             # picks omarchy theme or catppuccin
  lsp.lua                     # vim.lsp.config + LspAttach keymaps
  servers.lua                 # shared LSP server / formatter list
lua/plugins/                  # plugin specs — auto-imported by lazy
  ai/                         # sidekick, opencode, pi
  lsp/                        # mason, lspconfig, conform, nvim-lint, lazydev
  lang/                       # per-language plugins (unreal, latex, obsidian…)
  ui/                         # theme, transparent, lualine, …
  *.lua                       # editor mechanics (snacks, which-key, oil…)
```

Add a new plugin: drop a `<name>.lua` file into the right subdir. Lazy
auto-imports it. Each spec returns a single table.

## Discovering keymaps

- `<leader>?` — fuzzy-search every keymap
- Press `<leader>` and wait — which-key shows the submenu
- `:checkhealth` to verify plugins, LSPs, formatters

## Leader cheatsheet

`<leader>` is `<Space>`. Localleader is `\`.

| Group          | Prefix       | Notable chords                                            |
|----------------|--------------|-----------------------------------------------------------|
| AI             | `<leader>a`  | `as` Sidekick · `ao` OpenCode · `ap` Pi                   |
| Buffer         | `<leader>b`  | `bd` delete                                               |
| Code (LSP)     | `<leader>c`  | `ca` code action · `cR` rename file                       |
| Diagnostics    | `<leader>d`  | `dj` / `dk` next/prev                                     |
| Find           | `<leader>f`  | `ff` files · `fg` git files · `fk` keymaps · …            |
| Git            | `<leader>g`  | `gg` lazygit (Rex/Herdr pane) · `gs` status · `gd` diff · `gB` browse |
| LSP            | `<leader>l`  | `lf` format · `lr` rename                                 |
| Mail           | `<leader>m`  | (himalaya)                                                |
| Obsidian       | `<leader>o`  | `oo` switch · `on` new · `og` grep                        |
| Rename/restart | `<leader>r`  |                                                           |
| Search/symbols | `<leader>s`  | `ss` LSP symbols · `sg` grep                              |
| UI/toggles     | `<leader>u`  | `uz` zen · `uw` wrap · `ud` diagnostics · `uC` colorscheme |

Single direct chords: `<leader><space>` smart-find · `<leader>,` buffers ·
`<leader>:` cmd history · `<leader>.` scratch · `<leader>e` file tree ·
`<leader>n` notifications · `<leader>w` save · `<leader>?` keymap search.

LSP nav (no leader): `gd` def · `gD` decl · `gr` refs · `gI` impl · `gy` type · `K` hover · `gl` line diagnostics.

Inside Rex, `<C-/>` (or `<C-_>`) opens a shell beside the editor and `<leader>gg`
opens Lazygit, both in the current directory. The existing pane helper targets
`REX_BLOCK` explicitly, so another client's focus cannot redirect the split.
Sidekick also uses real Rex panes: `<leader>ai` starts/focuses Pi, `<leader>as`
selects agents or sends a visual selection, and `<leader>af` sends file context.
Discovery is limited to the editor's current Rex session on the local Linux/WSL
server. Agents are identified by their process, not pane labels. Input is refused
if the agent has exited, been replaced, been suspended, or yielded the foreground
to a subprocess; retry when the agent owns terminal input again.

Herdr inside Rex keeps using Herdr. With tmux/Zellij markers, Sidekick retains
its usual backend and these pane shortcuts report unsupported nesting. Start
Neovim directly in a clean Rex shell to use the Rex backend. A new agent has
three seconds to become identifiable; a timeout leaves its pane for inspection
and does not send the pending prompt. Check that pane before retrying.
`tool.env` overrides are saved by Rex with the terminal: do not put secrets there.

Rex sessions also use the OSC 52 clipboard provider for copies to the focused
client. Paste retains the existing preference for a host Wayland clipboard
when available; use the Rex app's Paste action for text copied on the phone.
See [Rex migration](../../docs/rex-migration.md) for the remaining checks.

## Conventions

- Plugin specs prefer declarative `opts = {...}` over `config = function()`. Use `config` only when you need work *after* setup (post-setup keymaps, custom autocmds, etc.).
- Keymaps go in the spec's `keys = {...}` block so lazy.nvim can use them as load triggers.
- Group labels for which-key live in `lua/plugins/which-key.lua`.
- `stylua.toml` at the repo root drives formatting. Save runs conform's `format_on_save`.

## License

Personal config. No license; do whatever.
