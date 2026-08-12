# Herdr Edge Nav

A [Herdr](https://herdr.dev) plugin for directional pane navigation and resizing that crosses into adjacent tabs and workspaces when you hit a pane edge, with configurable wrap-around.

- Moving **left/right** at the edge of a tab's panes crosses into the adjacent tab (and wraps around at the ends).
- Moving **up/down** at the edge of a workspace's panes crosses into the adjacent workspace (and wraps around at the ends).
- Resizing works the same way in all four directions, adjusting the focused pane's split.
- **Neovim-aware**: the same keys move/resize between Neovim splits first, only crossing into Herdr at a Neovim window edge — see [Neovim integration](#neovim-integration).

## Requirements

- Herdr >= 0.7.0
- `bash`
- `jq`
- Linux or macOS
- Neovim >= 0.10 (only for the optional Neovim integration)

## Installation

Copy or symlink this repository into your Herdr plugins directory, then reload Herdr's config.

## Configuration

Bind the actions in `~/.config/herdr/config.toml`, for example:

```toml
[[keys.command]]
key = "ctrl+h"
type = "plugin_action"
command = "herdr-edge-nav.nav-left"

[[keys.command]]
key = "ctrl+l"
type = "plugin_action"
command = "herdr-edge-nav.nav-right"

[[keys.command]]
key = "ctrl+k"
type = "plugin_action"
command = "herdr-edge-nav.nav-up"

[[keys.command]]
key = "ctrl+j"
type = "plugin_action"
command = "herdr-edge-nav.nav-down"
```

Available actions: `nav-left`, `nav-right`, `nav-up`, `nav-down`, `resize-left`, `resize-right`, `resize-up`, `resize-down`.

### Plugin options

Options are read from `$HERDR_PLUGIN_CONFIG_DIR/herdr-edge-nav.conf` (created with defaults on first run if missing):

```
traverse-tabs=true
traverse-workspace=true
wrap=true
```

- `traverse-tabs` — allow left/right navigation to cross into an adjacent tab.
- `traverse-workspace` — allow up/down navigation to cross into an adjacent workspace.
- `wrap` — wrap around to the opposite tab/workspace (or opposite pane edge) when there's nowhere further to go.
- `unzoom-on-nav` — Neovim-only: auto-unzoom before navigating away from a zoomed pane (default `true`; the bash scripts ignore this key).

## Neovim integration

Herdr intercepts a bound chord before it ever reaches the focused pane — so
without this integration, pressing `ctrl+h` while Neovim is running in a
Herdr pane jumps straight to a neighboring Herdr pane/tab/workspace, with no
awareness of Neovim's own window splits. This plugin fixes that: the same
keys move between Neovim splits first, and only cross into Herdr once
Neovim itself is at a window edge.

**Installation only — no `setup()` call needed.** `~/.config/herdr/config.toml`
stays the single source of truth for which chords are bound; on startup, if
`HERDR_ENV == '1'`, the plugin reads whichever `ctrl+h`-style chords are
already bound to `herdr-edge-nav.nav-*`/`herdr-edge-nav.resize-*` there and
wires up matching Neovim keymaps automatically. Outside a Herdr session it's
a complete no-op. Rebind a key in `config.toml` and reload — both the plain
shell pane behavior and the Neovim keymap follow automatically.

### vim.pack (Neovim >= 0.12)

```lua
vim.pack.add({
  { src = 'https://github.com/sebcbi1/herdr-edge-nav', name = 'herdr-edge-nav' },
  -- Local development: { src = '/path/to/herdr-edge-nav', name = 'herdr-edge-nav' },
})
```

### lazy.nvim

```lua
{
  'sebcbi1/herdr-edge-nav',
  cond = vim.env.HERDR_ENV == '1',
  event = 'VeryLazy',
}
```

### packer.nvim

```lua
use 'sebcbi1/herdr-edge-nav'
```

### Scope boundary

Only direct (non-prefix) chords are auto-derived — matching every real
`herdr-edge-nav` binding (`ctrl+h`, `alt+h`, ...). A `"prefix+h"`-style
binding isn't a single terminal chord and can't be forwarded into Neovim via
`herdr pane send-keys` the same way, so it won't produce a Neovim keymap.

### How it works

```text
You press ctrl+h in a Herdr pane running Neovim:

  ┌─ Herdr intercepts the key (plugin_action keybind), scripts/nav.sh runs
  │
  ├─ Is the focused pane running Neovim? (herdr pane process-info)
  │   │
  │   ├─ YES → forward "ctrl+h" into that pane (herdr pane send-keys)
  │   │         └─ the Neovim plugin receives it as a normal keypress
  │   │              ├─ a window to the left? → move within Neovim
  │   │              └─ at Neovim's own edge? → herdr pane focus/tab/workspace
  │   │                   (same traverse-tabs/traverse-workspace/wrap policy)
  │   │
  │   └─ NO (plain shell, etc.) → today's pane/tab/workspace crossing, unchanged
  │
  └─ Result: the same keys move you everywhere
```

Full feature set on the Neovim side, ported from
[herdr-splits.nvim](https://github.com/lmilojevicc/herdr-splits.nvim) (same
author's sibling project, generalized here to also cross workspaces on the
vertical axis, not just tabs horizontally):

- Count-prefix (`3<C-h>` moves three splits left).
- Sidebar/floating-window awareness (neo-tree, snacks, aerial, Trouble,
  dadbod-ui, quickfix, and true floating windows never get resize/nav
  trapped inside them; embedded floats like a snacks explorer float are
  treated as sidebars).
- Zoom-aware: auto-unzooms before navigating away from a zoomed pane
  (`unzoom-on-nav`).
- `at_edge` Neovim window-edge behavior (`wrap` default, `stop`, `split`, or
  a custom function) — the outer authority: it's only reached once
  `traverse-tabs`/`traverse-workspace`/`wrap` have nothing left to do.

### Optional escape hatch

`require('herdr-edge-nav').setup(opts)` accepts overrides for anything not
derived from `config.toml` (`at_edge`, `neovim_amount`, `ignored_filetypes`,
`ignored_buftypes`, `floating_zindex_max`, `ignore_previewwindows`,
`move_cursor_same_row`, `herdr_bin`) — never required, since
`plugin/herdr-edge-nav.lua` already calls `setup()` automatically.

## Project layout

- `herdr-plugin.toml` — plugin manifest and action definitions.
- `scripts/lib.sh` — shared helpers (config loading, direction math, edge-walking, Neovim detection, config.toml key lookup).
- `scripts/nav.sh` — pane/tab/workspace navigation logic; forwards to Neovim when it's the focused pane.
- `scripts/resize.sh` — pane resize logic; forwards to Neovim when it's the focused pane.
- `lua/herdr-edge-nav/` — the Neovim plugin (`config.lua` reads config.toml + herdr-edge-nav.conf, `herdr.lua` wraps the `herdr` CLI, `win.lua` handles Neovim window-edge detection, `nav.lua`/`resize.lua` implement the seamless behavior, `init.lua` is the public API).
- `plugin/herdr-edge-nav.lua` — autoload bootstrap gated on `HERDR_ENV`.

## Credits

Neovim-side behavior ported from and inspired by
[herdr-splits.nvim](https://github.com/lmilojevicc/herdr-splits.nvim) by
[lmilojevicc](https://github.com/lmilojevicc) — thanks for the original
implementation this plugin builds on.

## License

[MIT](LICENSE)
