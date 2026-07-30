#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
. ./lib.sh

direction=${1:?usage: nav.sh left|right|up|down}

# If the focused pane is running Neovim, forward the bound chord into it
# instead of acting directly. The herdr-edge-nav Neovim plugin owns
# edge-crossing for its own window splits and calls back into `herdr` itself
# once it reaches its own edge -- forwarding here unconditionally would loop.
if is_vim_pane "$pane_id"; then
    case "$direction" in
        left) default_key="ctrl+left" ;;
        right) default_key="ctrl+right" ;;
        up) default_key="ctrl+up" ;;
        down) default_key="ctrl+down" ;;
    esac
    key=$(resolve_bound_key "nav-$direction" "$default_key")
    exec "$herdr_bin" pane send-keys "$pane_id" "$key"
fi

axis=$(axis_for_direction "$direction")
offset=$(offset_for_direction "$direction")
opposite=$(opposite_direction "$direction")

edges=$("$herdr_bin" pane edges --pane "$pane_id")
at_edge=$(printf '%s' "$edges" | jq -r --arg direction "$direction" '.result.edges[$direction]')

if [ "$at_edge" != "true" ]; then
    exec "$herdr_bin" pane focus --pane "$pane_id" --direction "$direction"
fi

if [ "$axis" = "tab" ]; then
    traverse=$(config_get "traverse-tabs" "true")
else
    traverse=$(config_get "traverse-workspace" "true")
fi
wrap=$(config_get "wrap" "true")

# Already at the edge with nowhere to cross into: wrap inside the current
# tab/workspace by walking to its opposite edge, or stay put.
if [ "$traverse" != "true" ]; then
    if [ "$wrap" = "true" ]; then
        walk_to_edge "$pane_id" "$opposite"
    fi
    exit 0
fi

if [ "$axis" = "tab" ]; then
    list=$("$herdr_bin" tab list --workspace "$workspace_id")
    count=$(printf '%s' "$list" | jq -r '.result.tabs | length')
    current=$(printf '%s' "$list" | jq -r '.result.tabs | map(.focused) | index(true)')
else
    list=$("$herdr_bin" workspace list)
    count=$(printf '%s' "$list" | jq -r '.result.workspaces | length')
    current=$(printf '%s' "$list" | jq -r '.result.workspaces | map(.focused) | index(true)')
fi

if [ "$current" = "null" ] || [ "$count" -eq 0 ]; then
    exit 0
fi

next_index=$((current + offset))

if [ "$next_index" -ge 0 ] && [ "$next_index" -lt "$count" ]; then
    if [ "$axis" = "tab" ]; then
        target=$(printf '%s' "$list" | jq -r --argjson i "$next_index" '.result.tabs[$i].tab_id')
        "$herdr_bin" tab focus "$target" >/dev/null
    else
        target=$(printf '%s' "$list" | jq -r --argjson i "$next_index" '.result.workspaces[$i].workspace_id')
        "$herdr_bin" workspace focus "$target" >/dev/null
    fi
    exit 0
fi

# Already at the extreme tab/workspace in this direction: nothing to do
# unless wrap is enabled.
if [ "$wrap" != "true" ]; then
    exit 0
fi

wrap_index=$(((current + offset + count) % count))

if [ "$axis" = "tab" ]; then
    target=$(printf '%s' "$list" | jq -r --argjson i "$wrap_index" '.result.tabs[$i].tab_id')
    "$herdr_bin" tab focus "$target" >/dev/null
    start_pane=$(focused_pane_in_workspace "$workspace_id")
else
    target=$(printf '%s' "$list" | jq -r --argjson i "$wrap_index" '.result.workspaces[$i].workspace_id')
    "$herdr_bin" workspace focus "$target" >/dev/null
    start_pane=$(focused_pane_in_workspace "$target")
fi

if [ -n "$start_pane" ]; then
    walk_to_edge "$start_pane" "$opposite"
fi
