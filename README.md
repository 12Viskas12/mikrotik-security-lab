# MikroTik Security Lab: network isolation and printer spoofing defense

This is an experiment built with three MikroTik CHR instances (RouterOS 7) on
VirtualBox, running on Arch Linux. One router hands internet access to two
subordinate routers, and there is no ping or traffic visibility between
those two. One subordinate router has a printer on its network, and the
experiment tests whether an attacker can spoof the printer's MAC and IP to
reach it, and whether the mitigations actually stop that.

## Topology

```
                                         Internet
                                            |
                               (VirtualBox NAT, DHCP client)
                                            | ether1
                          +---------------------------------------+
                          |               MT-CORE                 |
                          |  ether2   192.168.56.11  <------------+--- Host-Only vboxnet0
                          |                                       |     (management network,
                          |  ether3                      ether4   |      reachable only from
                          +----+-----------------------------+----+      the host laptop)
                 10.0.1.0/30   |                             |   10.0.3.0/30
                   (link-a)    |                             |    (link-b)
                               |                             |
                     +---------+-------------+         +-----+-------------------+
                     |        MT-A           |         |        MT-B             |
                     |  ether2  10.0.1.2/30  |         |  ether2  10.0.3.2/30    |
                     |  ether1  192.168.56.12|         |ether1  192.168.56.13    |
                     |  ether3 -> LAN-A      |         |  br-lan -> LAN-B        |
                     |  192.168.1.1/24       |         |  192.168.2.1/24         |
                     |                       |         |  arp=reply-only         |
                     |                       |         |  dhcp-snooping=yes      |
                     +----------+------------+         +-+-------------+---------+
                                |                      ether3        ether4
                      +---------+---------+          (lan-b)       (lan-b-kali)
                      |     admin-pc      |              |              |
                      |   192.168.1.x     |      +---------+------+  +----+------+
                      +-------------------+      |   printer-f3   |  |  Kali     |
                                                 |   192.168.2.10 |  |(attacker) |
                                                 |    (static)    |  +-----------+
                                                 +--------+-------+
                                                          |  (same L2 segment
                                                 +--------+-------+   lan-b, port ether3)
                                                 |   camera-f2    |
                                                 |  192.168.2.20x |
                                                 +----------------+

 MT-CORE (forward):   LAN-A and LAN-B blocked in both directions
                       LAN traffic to the management network (192.168.56.0/24) blocked
 MT-A / MT-B (input):  LAN clients cannot reach the router itself except for DHCP
 MT-B (bridge filter): printer MAC clone and spoofed ARP for printer/gateway
                        arriving on ether4 (Kali's port) are dropped
```

## Addressing

| Node       | Interface | Address               | Role                           |
|------------|-----------|------------------------|-------------------------------|
| MT-CORE    | ether1    | DHCP (VirtualBox NAT)  | internet uplink, masquerade   |
| MT-CORE    | ether2    | 192.168.56.11/24       | management (Host-Only)        |
| MT-CORE    | ether3    | 10.0.1.1/30            | link to MT-A                  |
| MT-CORE    | ether4    | 10.0.3.1/30            | link to MT-B                  |
| MT-A       | ether1    | 192.168.56.12/24       | management                    |
| MT-A       | ether2    | 10.0.1.2/30            | link to MT-CORE               |
| MT-A       | ether3    | 192.168.1.1/24         | LAN-A, DHCP server            |
| MT-B       | ether1    | 192.168.56.13/24       | management                    |
| MT-B       | ether2    | 10.0.3.2/30            | link to MT-CORE               |
| MT-B       | br-lan (ether3+ether4) | 192.168.2.1/24 | LAN-B, DHCP server       |
| admin-pc   | n/a       | 192.168.1.10 (MAC AA:BB:CC:00:00:01) | LAN-A client    |
| printer-f3 | n/a       | 192.168.2.10 (MAC AA:BB:CC:00:00:10), static lease | printer, port ether3 (lan-b) |
| camera-f2  | n/a       | 192.168.2.200 (MAC 08:00:27:6B:61:F5), static lease | legitimate LAN-B client, port ether3 (lan-b) |
| Kali       | n/a       | pool 192.168.2.100-200 | attacker, port ether4 (lan-b-kali) |

The printer and the camera share the VirtualBox internal network `lan-b`
(bridge port `ether3`). Kali sits on a separate internal network,
`lan-b-kali` (bridge port `ether4`). This lets the bridge `br-lan` see which
physical port each MAC address arrives on, and filter spoofed traffic based
on that.

![admin-pc got a DHCP lease on LAN-A](screenshots/10-admin-pc-dhcp-lease.png)

## Mitigations

1. **Network isolation (MT-CORE, chain forward).** Drop between `ether3`
   (LAN-A) and `ether4` (LAN-B) in both directions, and drop between either
   LAN and the management network (`ether2`). Router management is allowed
   only from the laptop's address, `192.168.56.1`.
2. **Router self protection (MT-A/MT-B, chain input).** LAN clients can only
   reach the router for DHCP. Everything else to the router itself is
   dropped.
3. **LAN-B bridge protection (`br-lan`).** `arp=reply-only` (the router only
   answers ARP for addresses it already knows) and `dhcp-snooping=yes`
   (ports `ether3` and `ether4` are untrusted, so a rogue DHCP server on
   either one is ignored).
4. **Bridge filter rules on MT-B**, six in total:
   - `MAC-CLONE-PRINTER` (chain forward) and `MAC-CLONE-PRINTER-IN` (chain
     input) drop any frame carrying the printer's MAC
     (`AA:BB:CC:00:00:10`) arriving from a port other than its own
     (`ether3`), i.e. from the attacker's port (`ether4`).
   - `ARP-SPOOF-PRINTER` (forward) and `ARP-SPOOF-PRINTER-IN` (input) drop
     ARP traffic that claims the printer's IP (`192.168.2.10`) from
     `ether4`.
   - `ARP-SPOOF-GW` (on both ports) drops ARP traffic claiming the gateway
     address (`192.168.2.1`) from anyone but the router itself.
5. **Static DHCP leases** for the printer and the camera, so their
   addresses stay fixed and the rules above have a stable target.

## Attack scenarios and results

### Setup: attacker joins the printer's segment

Kali is attached to its own VirtualBox internal network, `lan-b-kali`, wired
to bridge port `ether4` on MT-B. It picks up a normal DHCP lease, proving the
L2 protections do not break legitimate clients on that port.

![Kali got an address on the printer's segment](screenshots/01-kali-attached-got-ip.png)

The first attempt to reach the printer and the camera failed with
`Destination Host Unreachable`, because VirtualBox's `Promiscuous Policy` on
MT-B's bridge ports was still `deny`, so the bridge could not forward
frames between ports at all:

![Printer and camera unreachable before the promiscuous fix](screenshots/02-kali-nmap-ping-before-promisc-fix.png)

After setting `nicpromisc3`/`nicpromisc4` to `allow-all` on MT-B, the bridge
forwards correctly and every host answers:

![All hosts reachable after the promiscuous fix](screenshots/03-kali-nmap-ping-after-promisc-fix.png)

### Test 1: printer MAC clone

Kali changes its MAC to the printer's and tries to get the printer's lease.

```bash
sudo ip link set eth0 down
sudo macchanger -m AA:BB:CC:00:00:10 eth0
sudo ip link set eth0 up
sudo dhcpcd eth0
ping -c3 192.168.2.1
```

Before the chain input rules were added, this actually worked: the DHCP
server handed Kali the printer's own address, `192.168.2.10`, because the
only rules in place at that point were in chain forward, and a DHCP request
is addressed to the router itself.

![DHCP leased the printer's own address to the cloned MAC](screenshots/04-mac-clone-dhcpcd-leased-printer-ip.png)

After adding `MAC-CLONE-PRINTER-IN` and `ARP-SPOOF-PRINTER-IN`, the same
attack failed. `dhcpcd` got no response, the interface fell back to a
link-local address (`169.254.x.x`), and `ping 192.168.2.1` returned
`Destination Host Unreachable`.

![MAC clone blocked, interface falls back to link-local](screenshots/05-mac-clone-blocked-169-254.png)

```
# MT-B, /interface bridge filter print stats
printer MAC only on printer port       forward  drop   128 packets
printer MAC to router from port4       input    drop    43 packets
```

### Test 2: spoofed ARP for the printer's address (arpspoof)

```bash
sudo arpspoof -i eth0 -t 192.168.2.199 192.168.2.10
```

MT-B log, 17 dropped ARP packets, `in:ether4 out:ether3`:

```
firewall,info ARP-SPOOF-PRINTER forward: in:ether4 out:ether3,
src-mac 08:00:27:C3:FB:76, dst-mac 08:00:27:6B:61:F5, eth-proto 0806
```

`/interface bridge filter print stats` shows 17 packets, 782 bytes, dropped
by the `fake ARP for printer IP` rule. On Kali, `ip neigh show` after the
attack still shows the printer's real MAC (`aa:bb:cc:00:00:10`), unchanged:

![ip neigh show still has the printer's real MAC after arpspoof](screenshots/06-arpspoof-ip-neigh-show.png)

### Test 3: rogue DHCP server

```bash
sudo dnsmasq -C /etc/dnsmasq_rogue.conf -d
```

![Rogue dnsmasq server started on Kali](screenshots/07-dnsmasq-rogue-started.png)

The rogue server on Kali saw the camera's `DHCPDISCOVER` and tried to answer
with `DHCPOFFER 192.168.2.152`:

![Rogue server sees DISCOVER and sends a fake OFFER](screenshots/08-dnsmasq-discover-offer.png)

The camera ended up with its legitimate lease, `192.168.2.200`, from the
real `dhcp-b` server on MT-B (confirmed by the timestamp in MT-B's DHCP
log). The rogue offer never reached the camera, because of
`dhcp-snooping=yes` on the untrusted port `ether4`.

### Test 4: bettercap, full duplex ARP spoofing (MITM)

```bash
sudo bettercap -iface eth0
set arp.spoof.targets 192.168.2.200
set arp.spoof.internal true
arp.spoof on
net.sniff on
```

![bettercap finds both endpoints and starts spoofing](screenshots/09-bettercap-targets-found.png)

Bettercap attacked in both directions at once, impersonating the printer and
the gateway. Both were blocked:

```
fake ARP for printer IP        forward  drop   54 packets
fake ARP for gateway on port4  forward  drop   37 packets
```

`/interface bridge host print` after the attack still shows the camera's MAC
(`08:00:27:6B:61:F5`) on `ether3` and Kali's MAC on `ether4`. No MAC was
reassigned to the wrong port in the bridge's table.

## Known limitation

The current rules protect specific addresses, the printer and the gateway.
If an attacker spoofed the camera's own address toward the printer, there is
no matching rule for that, and adding one per client address does not scale.
The proper fix is `arp-inspection=yes` on the bridge, which checks every ARP
packet against the DHCP lease table automatically. On this RouterOS 7.25.1
build, `/interface bridge set br-lan arp-inspection=yes` was not fully
tested, it is the next thing worth checking.

## Software versions

- RouterOS 7.25.1 (CHR)
- Kali Linux 2026.3
- Host: Arch Linux, VirtualBox

## Repository layout

```
mikrotik-security-lab/
|-- README.md
|-- LICENSE
|-- configs/
|   |-- mt-core.rsc
|   |-- mt-a.rsc
|   `-- mt-b.rsc
|-- scripts/
|   |-- 01-setup-virtualbox.sh
|   |-- 02-push-configs.sh
|   `-- 03-attach-kali.sh
`-- screenshots/
    |-- 01-kali-attached-got-ip.png
    |-- 02-kali-nmap-ping-before-promisc-fix.png
    |-- 03-kali-nmap-ping-after-promisc-fix.png
    |-- 04-mac-clone-dhcpcd-leased-printer-ip.png
    |-- 05-mac-clone-blocked-169-254.png
    |-- 06-arpspoof-ip-neigh-show.png
    |-- 07-dnsmasq-rogue-started.png
    |-- 08-dnsmasq-discover-offer.png
    |-- 09-bettercap-targets-found.png
    `-- 10-admin-pc-dhcp-lease.png
```

## Automated deployment

`configs/*.rsc` hold the full RouterOS configuration for each router,
reconstructed from the console session, not just a placeholder to fill in
later. `scripts/` rebuilds the VirtualBox side and loads them:

1. `01-setup-virtualbox.sh` creates the host-only management network,
   clones MT-A and MT-B from MT-CORE, wires every internal network
   (`link-a`, `link-b`, `lan-a`, `lan-b`, `lan-b-kali`), sets the
   promiscuous policy MT-B needs for the bridge to work, and starts the
   three routers headless.
2. On each router, reset the configuration and set an admin password
   once by hand over the serial console. RouterOS forces an interactive
   password change on first login, which a raw serial pipe cannot answer
   reliably, so this one step stays manual.
3. `02-push-configs.sh mt-core` (then `mt-a`, `mt-b`) feeds the matching
   `.rsc` file into that router's console line by line.
4. `03-attach-kali.sh /path/to/kali.vbox` registers the Kali VM and
   attaches it to the attacker's port.

For a byte-for-byte authoritative copy of the configuration, running
`/export file=mt-core` on the live router and swapping its output into
`configs/mt-core.rsc` (same for `mt-a`, `mt-b`) is still worth doing;
`/export` does not print passwords, so its output is safe to commit as is.

## Optional extras

- A clean screenshot of the final bridge filter rule set on MT-B:
  ```
  /interface bridge filter print
  ```
- A screenshot of the RouterOS version on any router:
  ```
  /system resource print
  ```
