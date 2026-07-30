#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
. ./lib.sh

direction=${1:?usage: resize.sh left|right|up|down}
case "$direction" in
    left | right) amount=0.01 ;;
    up | down) amount=0.02 ;;
    *) exit 2 ;;
esac

# If the focused pane is running Neovim, forward the bound chord into it
# instead of resizing directly -- the herdr-edge-nav Neovim plugin decides
# whether to resize a Neovim split or hand off to `herdr pane resize` itself.
if is_vim_pane "$pane_id"; then
    case "$direction" in
        left) default_key="alt+left" ;;
        right) default_key="alt+right" ;;
        up) default_key="alt+up" ;;
        down) default_key="alt+down" ;;
    esac
    key=$(resolve_bound_key "resize-$direction" "$default_key")
    exec "$herdr_bin" pane send-keys "$pane_id" "$key"
fi

exec "$herdr_bin" pane resize --pane "$pane_id" --direction "$direction" --amount "$amount"
