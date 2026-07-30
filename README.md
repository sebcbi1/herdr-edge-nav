# Herdr Edge Nav

A [Herdr](https://herdr.dev) plugin for directional pane navigation and resizing that crosses into adjacent tabs and workspaces when you hit a pane edge, with configurable wrap-around.

- Moving **left/right** at the edge of a tab's panes crosses into the adjacent tab (and wraps around at the ends).
- Moving **up/down** at the edge of a workspace's panes crosses into the adjacent workspace (and wraps around at the ends).
- Resizing works the same way in all four directions, adjusting the focused pane's split.

## Requirements

- Herdr >= 0.7.0
- `bash`
- `jq`
- Linux or macOS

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

## Project layout

- `herdr-plugin.toml` — plugin manifest and action definitions.
- `scripts/lib.sh` — shared helpers (config loading, direction math, edge-walking).
- `scripts/nav.sh` — pane/tab/workspace navigation logic.
- `scripts/resize.sh` — pane resize logic.
