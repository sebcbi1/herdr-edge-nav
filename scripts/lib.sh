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
