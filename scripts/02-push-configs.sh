#!/usr/bin/env bash
# Feeds the .rsc files in ../configs straight into each router's serial
# console, line by line, instead of pasting them by hand.
#
# Requirements:
#   - The router is already logged in at the RouterOS prompt (the admin
#     password must already be set; RouterOS forces a password change on
#     the very first login, and that prompt cannot be scripted reliably
#     over a raw serial pipe, so do that one step by hand first)
#   - socat is installed on the host
#
# Usage: ./02-push-configs.sh mt-core
#        ./02-push-configs.sh mt-a
#        ./02-push-configs.sh mt-b

set -euo pipefail

NAME="${1:?usage: $0 mt-core|mt-a|mt-b}"
SOCK="/tmp/${NAME}.sock"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RSC="$SCRIPT_DIR/../configs/${NAME}.rsc"

if [ ! -S "$SOCK" ]; then
    echo "No socket at $SOCK. Is the VM running with a serial console attached?"
    exit 1
fi
if [ ! -f "$RSC" ]; then
    echo "No config file at $RSC"
    exit 1
fi

echo "Pushing $RSC into $SOCK ..."
# A short delay between lines gives RouterOS time to execute each command
# before the next one arrives; sending the whole file at once can drop
# commands on a slow console.
while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    printf '%s\r\n' "$line" | socat - UNIX-CONNECT:"$SOCK"
    sleep 0.3
done < "$RSC"

echo "Done. Verify with /ip address print, /ip firewall filter print, etc."
