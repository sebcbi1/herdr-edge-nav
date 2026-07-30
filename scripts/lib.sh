#!/usr/bin/env bash
# Shared helpers for herdr-edge-nav action scripts. Sourced, not executed directly.

herdr_bin=${HERDR_BIN_PATH:-herdr}
pane_id=${HERDR_PANE_ID:-}
workspace_id=${HERDR_WORKSPACE_ID:-}

: "${pane_id:?herdr-edge-nav: missing HERDR_PANE_ID; run this inside Herdr}"
: "${workspace_id:?herdr-edge-nav: missing HERDR_WORKSPACE_ID; run this inside Herdr}"

config_dir=${HERDR_PLUGIN_CONFIG_DIR:-$HOME/.config/herdr/plugins/config/herdr-edge-nav}
config_file="$config_dir/herdr-edge-nav.conf"

ensure_config() {
    if [ ! -f "$config_file" ]; then
        mkdir -p "$config_dir"
        cat >"$config_file" <<'EOF'
traverse-tabs=true
traverse-workspace=true
wrap=true
EOF
    fi
}

# config_get <key> <default> -> value from herdr-edge-nav.conf, or <default>.
config_get() {
    local key=$1 default=$2 line value
    ensure_config
    line=$(grep -m1 "^${key}=" "$config_file" || true)
    value=${line#*=}
    printf '%s' "${value:-$default}"
}

# left/right move within a tab's row of panes and cross into adjacent tabs;
# up/down move within a workspace's stack and cross into adjacent workspaces.
axis_for_direction() {
    case "$1" in
        left | right) printf 'tab' ;;
        up | down) printf 'workspace' ;;
        *) exit 2 ;;
    esac
}

offset_for_direction() {
    case "$1" in
        left | up) printf -- '-1' ;;
        right | down) printf '1' ;;
        *) exit 2 ;;
    esac
}

opposite_direction() {
    case "$1" in
        left) printf 'right' ;;
        right) printf 'left' ;;
        up) printf 'down' ;;
        down) printf 'up' ;;
        *) exit 2 ;;
    esac
}

# focused_pane_in_workspace <workspace_id> -> pane_id currently focused there.
focused_pane_in_workspace() {
    "$herdr_bin" pane list --workspace "$1" | jq -r '.result.panes[] | select(.focused) | .pane_id' | head -n1
}

# walk_to_edge <start_pane_id> <direction> -> repeatedly focuses in <direction>
# starting from <start_pane_id> until there is no neighbor left, landing on
# the extreme pane on that side (used to land on the "opposite" pane after a
# wrap: e.g. moving right and wrapping to the first tab lands on its
# leftmost pane by walking left from wherever that tab last had focus).
walk_to_edge() {
    local cur=$1 dir=$2 response changed next
    local i=0 max=64
    while [ "$i" -lt "$max" ]; do
        response=$("$herdr_bin" pane focus --pane "$cur" --direction "$dir")
        changed=$(printf '%s' "$response" | jq -r '.result.focus.changed')
        if [ "$changed" != "true" ]; then
            break
        fi
        next=$(printf '%s' "$response" | jq -r '.result.focus.focused_pane_id // empty')
        if [ -z "$next" ]; then
            break
        fi
        cur=$next
        i=$((i + 1))
    done
}

# is_vim_pane <pane_id> -> true if that pane's foreground process is vim/nvim
# (or a variant: view, gvim, nvim-qt, vimdiff, ...). Used so a bound nav/resize
# chord can be forwarded into Neovim instead of acted on directly, letting the
# herdr-edge-nav Neovim plugin own edge-crossing for its own window splits.
is_vim_pane() {
    local pane_id=$1 info
    [ -n "$pane_id" ] || return 1
    info=$("$herdr_bin" pane process-info --pane "$pane_id" 2>/dev/null) || return 1
    printf '%s' "$info" | grep -qiE '"name"[[:space:]]*:[[:space:]]*"(g?(view|l?n?vim?x?)(diff)?)"'
}

# resolve_bound_key <action_id> <fallback_key> -> the chord bound in
# config.toml to `herdr-edge-nav.<action_id>` (e.g. "ctrl+left"), or
# <fallback_key> if no such binding exists. Scans [[keys.command]] blocks,
# skipping commented-out lines. Assumes the real-world field order
# (key, type, command) that every herdr-edge-nav config example uses -- same
# fragile-by-design tradeoff the JSON greps elsewhere in this file make.
resolve_bound_key() {
    local action_id=$1 fallback=$2 config_path value
    config_path="${HERDR_CONFIG_PATH:-$HOME/.config/herdr/config.toml}"
    if [ -r "$config_path" ]; then
        value=$(awk -v want="herdr-edge-nav.${action_id}" '
            /^[[:space:]]*#/ { next }
            /^[[:space:]]*\[\[keys\.command\]\]/ { key=""; type=""; command=""; next }
            /^[[:space:]]*key[[:space:]]*=/ {
                line=$0; sub(/^[^"]*"/, "", line); sub(/".*/, "", line); key=line
            }
            /^[[:space:]]*type[[:space:]]*=/ {
                line=$0; sub(/^[^"]*"/, "", line); sub(/".*/, "", line); type=line
            }
            /^[[:space:]]*command[[:space:]]*=/ {
                line=$0; sub(/^[^"]*"/, "", line); sub(/".*/, "", line); command=line
                if (type == "plugin_action" && command == want) {
                    print key
                }
            }
        ' "$config_path" 2>/dev/null | tail -n 1)
    fi
    printf '%s' "${value:-$fallback}"
}
