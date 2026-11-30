#!/usr/bin/env bash
# Builds the VirtualBox side of the lab: the management network, three
# MikroTik CHR VMs, and the two internal segments inside LAN-B.
#
# What it assumes:
#   - MT-CORE already exists as a VM with a CHR disk attached, name "MT-CORE"
#   - admin-pc, printer-f3 and camera-f2 already exist as VMs
#   - A CHR image is available if MT-CORE does not exist yet; see the
#     comment near CHR_VDI below
#   - Run this with MT-CORE powered off
#
# Usage: ./01-setup-virtualbox.sh

set -euo pipefail

CHR_VDI="$HOME/Downloads/chr-7.25.1.vdi"   # path to a CHR disk image, used only if MT-CORE needs to be created from scratch
HOSTONLY_IP="192.168.56.1"

echo "== Host-only network =="
if ! VBoxManage list hostonlyifs | grep -q vboxnet0; then
    VBoxManage hostonlyif create
fi
VBoxManage hostonlyif ipconfig vboxnet0 --ip "$HOSTONLY_IP" --netmask 255.255.255.0

echo "== MT-CORE =="
if ! VBoxManage list vms | grep -q '"MT-CORE"'; then
    echo "MT-CORE does not exist yet. Create it manually once from $CHR_VDI,"
    echo "then re-run this script."
    exit 1
fi
VBoxManage modifyvm "MT-CORE" \
    --nic1 nat --nic2 hostonly --hostonlyadapter2 vboxnet0 \
    --nic3 intnet --intnet3 link-a \
    --nic4 intnet --intnet4 link-b \
    --uart1 0x3F8 4 --uartmode1 server /tmp/mt-core.sock

echo "== MT-A, MT-B (clones of MT-CORE) =="
for name in MT-A MT-B; do
    if ! VBoxManage list vms | grep -q "\"$name\""; then
        VBoxManage clonevm "MT-CORE" --name "$name" --register
    fi
done

VBoxManage modifyvm "MT-A" \
    --nic1 hostonly --hostonlyadapter1 vboxnet0 \
    --nic2 intnet --intnet2 link-a \
    --nic3 intnet --intnet3 lan-a \
    --nic4 none \
    --uartmode1 server /tmp/mt-a.sock

VBoxManage modifyvm "MT-B" \
    --nic1 hostonly --hostonlyadapter1 vboxnet0 \
    --nic2 intnet --intnet2 link-b \
    --nic3 intnet --intnet3 lan-b \
    --nic4 intnet --intnet4 lan-b-kali \
    --nicpromisc3 allow-all --nicpromisc4 allow-all \
    --uartmode1 server /tmp/mt-b.sock

echo "== LAN clients =="
VBoxManage modifyvm "admin-pc"   --nic1 intnet --intnet1 lan-a
VBoxManage modifyvm "printer-f3" --nic1 intnet --intnet1 lan-b
VBoxManage modifyvm "camera-f2"  --nic1 intnet --intnet1 lan-b

echo "== Starting routers headless =="
for vm in MT-CORE MT-A MT-B; do
    VBoxManage startvm "$vm" --type headless
done

echo "Waiting for RouterOS to come up..."
sleep 40
ls -l /tmp/mt-core.sock /tmp/mt-a.sock /tmp/mt-b.sock

cat <<MSG

Routers are up. On each one, over its serial console, run:
  /system reset-configuration no-defaults=yes skip-backup=yes
then log in again and set a password when asked, before running
02-push-configs.sh.

Connect to a console with:
  socat -,raw,echo=0,escape=0x1d UNIX-CONNECT:/tmp/mt-core.sock
  socat -,raw,echo=0,escape=0x1d UNIX-CONNECT:/tmp/mt-a.sock
  socat -,raw,echo=0,escape=0x1d UNIX-CONNECT:/tmp/mt-b.sock
MSG
