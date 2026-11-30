#!/usr/bin/env bash
# Registers a Kali Linux VirtualBox VM and attaches it to MT-B's attacker
# port (lan-b-kali, bridge port ether4).
#
# Usage: ./03-attach-kali.sh /path/to/kali-linux-xxxx-virtualbox-amd64.vbox

set -euo pipefail

VBOX_FILE="${1:?usage: $0 /path/to/kali.vbox}"

VBoxManage registervm "$VBOX_FILE"
NAME=$(VBoxManage list vms | grep -i kali | tail -1 | sed -E 's/^"([^"]+)".*/\1/')

echo "Registered as: $NAME"

VBoxManage modifyvm "$NAME" \
    --nic1 intnet --intnet1 lan-b-kali \
    --nicpromisc1 allow-all \
    --nic2 none --nic3 none --nic4 none

VBoxManage startvm "$NAME"

cat <<MSG

Kali is starting with a UI window (there is no serial console on this
image). Default credentials: kali / kali.

Once it is up, check that it got an address from the 192.168.2.100-200
pool:
  ip a show eth0
MSG
