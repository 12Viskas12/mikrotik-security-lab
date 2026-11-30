# MT-A / RouterOS 7.25.1
# Reconstructed from the console session. Import on a freshly reset CHR with:
#   /import file=mt-a.rsc

/system identity set name=MT-A

/ip address add address=192.168.56.12/24 interface=ether1
/ip address add address=10.0.1.2/30 interface=ether2
/ip address add address=192.168.1.1/24 interface=ether3

/ip route add dst-address=0.0.0.0/0 gateway=10.0.1.1

/ip pool add name=pool-a ranges=192.168.1.100-192.168.1.200
/ip dhcp-server network add address=192.168.1.0/24 gateway=192.168.1.1 dns-server=8.8.8.8
/ip dhcp-server add name=dhcp-a interface=ether3 address-pool=pool-a disabled=no

/ip firewall nat add chain=srcnat out-interface=ether2 action=masquerade

# Optional: pin admin-pc to a fixed address instead of the pool
# /ip dhcp-server lease add address=192.168.1.10 mac-address=AA:BB:CC:00:00:01 server=dhcp-a comment=admin-pc

# Management access: only the laptop may reach this router
/ip firewall filter add chain=input connection-state=established,related action=accept comment="mgmt: established"
/ip firewall filter add chain=input in-interface=ether1 src-address=192.168.56.1 action=accept comment="mgmt: only laptop"
/ip firewall filter add chain=input in-interface=ether1 action=drop comment="mgmt: drop everything else"

# LAN-A may only reach the router for DHCP
/ip firewall filter add chain=input protocol=udp dst-port=67 in-interface=ether3 action=accept comment="LAN-A: DHCP"
/ip firewall filter add chain=input in-interface=ether3 action=drop log=yes log-prefix="LAN-A-TO-ROUTER" comment="LAN-A cannot touch router"
/ip firewall filter add chain=input action=drop comment="drop all other input"
