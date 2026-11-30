# MT-CORE / RouterOS 7.25.1
# Reconstructed from the console session. Import on a freshly reset CHR with:
#   /import file=mt-core.rsc
# Run this after /system reset-configuration no-defaults=yes skip-backup=yes
# and after setting an admin password (first login forces a password change).

/system identity set name=MT-CORE

# Internet uplink (VirtualBox NAT)
/ip dhcp-client add interface=ether1 disabled=no

# Management (Host-Only network, reachable only from the laptop)
/ip address add address=192.168.56.11/24 interface=ether2

# Links to the subordinate routers
/ip address add address=10.0.1.1/30 interface=ether3
/ip address add address=10.0.3.1/30 interface=ether4

# Routes to each subordinate LAN
/ip route add dst-address=192.168.1.0/24 gateway=10.0.1.2
/ip route add dst-address=192.168.2.0/24 gateway=10.0.3.2

# NAT for the whole lab
/ip firewall nat add chain=srcnat out-interface=ether1 action=masquerade

# Management access: only the laptop may reach this router
/ip firewall filter add chain=input connection-state=established,related action=accept comment="mgmt: established"
/ip firewall filter add chain=input in-interface=ether2 src-address=192.168.56.1 action=accept comment="mgmt: only laptop"
/ip firewall filter add chain=input in-interface=ether2 action=drop comment="mgmt: drop everything else"

# LAN-A and LAN-B isolation
/ip firewall filter add chain=forward connection-state=established,related action=accept comment="fwd: established"
/ip firewall filter add chain=forward connection-state=invalid action=drop comment="fwd: invalid"
/ip firewall filter add chain=forward in-interface=ether3 out-interface=ether4 action=drop log=yes log-prefix="A-TO-B" comment="isolate A -> B"
/ip firewall filter add chain=forward in-interface=ether4 out-interface=ether3 action=drop log=yes log-prefix="B-TO-A" comment="isolate B -> A"
/ip firewall filter add chain=forward out-interface=ether2 action=drop comment="nobody reaches mgmt net"
/ip firewall filter add chain=forward in-interface=ether2 action=drop comment="mgmt net does not forward"

# Keep the DHCP client lease on ether1 working, then drop everything else
/ip firewall filter add chain=input protocol=udp src-port=67 dst-port=68 in-interface=ether1 action=accept comment="WAN: DHCP client reply"
/ip firewall filter add chain=input action=drop comment="drop all other input"
