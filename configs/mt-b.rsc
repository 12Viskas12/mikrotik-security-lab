# MT-B / RouterOS 7.25.1
# Reconstructed from the console session. Import on a freshly reset CHR with:
#   /import file=mt-b.rsc
#
# Before this import, set the VirtualBox adapters for ether3 and ether4 to
# Promiscuous Policy "allow-all" (nicpromisc3/nicpromisc4), otherwise the
# bridge below cannot forward frames between the printer's port and the
# attacker's port, and the whole scenario is unreachable.

/system identity set name=MT-B

/ip address add address=192.168.56.13/24 interface=ether1
/ip address add address=10.0.3.2/30 interface=ether2
/ip route add dst-address=0.0.0.0/0 gateway=10.0.3.1
/ip firewall nat add chain=srcnat out-interface=ether2 action=masquerade

# LAN-B bridge: ether3 carries the printer and the camera, ether4 carries
# the attacker. Keeping them on separate ports lets the bridge filter below
# tell them apart.
/interface bridge add name=br-lan
/interface bridge port add bridge=br-lan interface=ether3
/interface bridge port add bridge=br-lan interface=ether4
/interface bridge set br-lan arp=reply-only dhcp-snooping=yes

/ip address add address=192.168.2.1/24 interface=br-lan
/ip pool add name=pool-b ranges=192.168.2.100-192.168.2.200
/ip dhcp-server network add address=192.168.2.0/24 gateway=192.168.2.1 dns-server=8.8.8.8
/ip dhcp-server add name=dhcp-b interface=br-lan address-pool=pool-b disabled=no add-arp=yes

/ip dhcp-server lease add address=192.168.2.10 mac-address=AA:BB:CC:00:00:10 server=dhcp-b comment=printer
/ip dhcp-server lease add address=192.168.2.200 mac-address=08:00:27:6B:61:F5 server=dhcp-b comment=camera

# Management access: only the laptop may reach this router
/ip firewall filter add chain=input connection-state=established,related action=accept comment="mgmt: established"
/ip firewall filter add chain=input in-interface=ether1 src-address=192.168.56.1 action=accept comment="mgmt: only laptop"
/ip firewall filter add chain=input in-interface=ether1 action=drop comment="mgmt: drop everything else"

# LAN-B may only reach the router for DHCP
/ip firewall filter add chain=input protocol=udp dst-port=67 in-interface=br-lan action=accept comment="LAN-B: DHCP"
/ip firewall filter add chain=input in-interface=br-lan action=drop log=yes log-prefix="LAN-B-TO-ROUTER" comment="LAN-B cannot touch router"
/ip firewall filter add chain=input action=drop comment="drop all other input"

# Printer MAC clone and spoofed ARP, blocked at the bridge
/interface bridge filter add chain=forward in-interface=ether4 src-mac-address=AA:BB:CC:00:00:10/FF:FF:FF:FF:FF:FF action=drop log=yes log-prefix=MAC-CLONE-PRINTER comment="printer MAC only on printer port"
/interface bridge filter add chain=forward in-interface=ether4 mac-protocol=arp arp-src-address=192.168.2.10/32 action=drop log=yes log-prefix=ARP-SPOOF-PRINTER comment="fake ARP for printer IP"
/interface bridge filter add chain=forward in-interface=ether3 mac-protocol=arp arp-src-address=192.168.2.1/32 action=drop log=yes log-prefix=ARP-SPOOF-GW comment="fake ARP for gateway on port3"
/interface bridge filter add chain=forward in-interface=ether4 mac-protocol=arp arp-src-address=192.168.2.1/32 action=drop log=yes log-prefix=ARP-SPOOF-GW comment="fake ARP for gateway on port4"
/interface bridge filter add chain=input in-interface=ether4 src-mac-address=AA:BB:CC:00:00:10/FF:FF:FF:FF:FF:FF action=drop log=yes log-prefix=MAC-CLONE-PRINTER-IN comment="printer MAC to router from port4"
/interface bridge filter add chain=input in-interface=ether4 mac-protocol=arp arp-src-address=192.168.2.10/32 action=drop log=yes log-prefix=ARP-SPOOF-PRINTER-IN comment="fake printer ARP to router"
