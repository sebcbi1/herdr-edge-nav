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

exec "$herdr_bin" pane resize --pane "$pane_id" --direction "$direction" --amount "$amount"
