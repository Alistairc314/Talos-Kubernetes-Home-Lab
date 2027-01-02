# OPNsense home router

> Last updated: January 2027

I replaced the routing role of an ISP router with OPNsense on a dedicated mini PC, on a live home network. It terminates the fibre connection, routes and NATs the network, serves DHCP and gives me remote access.

**Scope:** firewall rules are the OPNsense defaults. This setup does not yet have custom rules or VLANs.

## Environment

| Component | Detail |
|---|---|
| Router | Lenovo ThinkCentre M710q, two NICs: em0 (WAN), igc0 (LAN) |
| Software | OPNsense 26.7.11p3 (amd64) |
| Connection | FTTP through an ONT, PPPoE, no VLAN tag, TCP MSS clamped to 1452 |
| LAN | 192.168.1.0/24, OPNsense at 192.168.1.1 |
| DHCP | Kea DHCPv4, pool .100 to .199 |
| DNS | Pi-hole (192.168.1.200) first, OPNsense second |
| ISP router | EE Smart Hub 6 Plus at 192.168.1.254: access point only, DHCP and IPv6 off |
| Kubernetes node | ThinkCentre M710q, Talos Linux, reserved at 192.168.1.10 |
| Remote access | Tailscale subnet router (`os-tailscale` plugin) |

## Architecture

```
FTTP ONT
   |
  em0 (WAN, PPPoE)
OPNsense
  igc0 (LAN) 192.168.1.1/24
   |

EE Smart Hub LAN port (switch and Wi-Fi only) 192.168.1.254
   |-- Wi-Fi clients
   |-- Desktop PC
   `-- Talos node 192.168.1.10 (runs Pi-hole)
```

![Dashboard, January 2027](Screenshoots/DashboardLobbyOPNsense.png)

## Design decisions

**Dedicated hardware.** OPNsense is based on FreeBSD, so it runs on its own machine, not as a container on the Kubernetes node.

**Keeping the ISP router.** It has no bridge or access point mode, and it would not let me change its LAN address. With DHCP off and OPNsense plugged into one of its LAN ports, it works as a switch and access point.

**Building in two stages.** OPNsense first ran behind the ISP router (double NAT) on 10.10.10.0/24, so I could configure it without taking the household offline. The LAN could only move to 192.168.1.0/24 once the WAN no longer used that range.

**Two DNS resolvers, with a cost.** A second resolver keeps names resolving if the single-node cluster running Pi-hole is down. Clients do not always use resolvers in order, so some queries can skip filtering.

![kea Reservations, January 2027](Screenshoots/KeaReservations.png)
## Troubleshooting

**No internet on the admin PC after recabling**

| Step | Detail |
|---|---|
| Symptom | The PC had no internet straight after the cutover |
| Test | Pinged 1.1.1.1 from OPNsense itself: 617 of 617 replies |
| Conclusion | WAN and router were working, so the fault was on the PC |
| Cause and fix | A VPN client's kill switch was blocking traffic; disconnecting it restored access |

**DNS failing on one PC (before the migration)**

| Step | Detail |
|---|---|
| Symptom | An Ubuntu PC could not reach Pi-hole: port 53 timed out over UDP and TCP |
| Test | A second PC on the same network could reach it |
| Cause and fix | A VPN client was blocking local network traffic; changed its local network setting |

## What I did

**Build behind the ISP router**

1. Installed OPNsense on the mini PC, with the WAN taking a DHCP address from the ISP router.

**Prepare the cutover**

2. Created the PPPoE device on em0.
3. Checked with `talosctl get routespecs` that the node's default route came from DHCP, so it needed no configuration change.
4. Built the Kea subnet, gateway and DNS options, and reserved the node's address by MAC.
5. Backed up the OPNsense configuration and recorded the ISP router's settings for rollback.

**Cut over**

6. Assigned the WAN to PPPoE, set the WAN MSS field to 1492 (a TCP MSS of 1452), turned IPv6 off and blocked private and bogon networks on the WAN.
7. Recabled, moved the LAN to 192.168.1.1, enabled Kea and turned off DHCP on the ISP router.
8. Rebooted the Talos node to take a fresh lease.

## How I checked it

- The PPPoE log showed the ISP assigning the public address and DNS servers.
- The node returned at 192.168.1.10 with its default route through 192.168.1.1.
- Service addresses stayed the same and every workload returned to Running.
- The live firewall log showed unsolicited inbound connections blocked by the default WAN rules.
- From a Windows laptop outside the LAN, `kubectl get nodes` returned the node as Ready.

## Lessons learned

- Ping from the router first. One test separated a PC fault from a WAN fault.
- PPPoE is not offered on the WAN until a PPPoE device exists and the WAN is assigned to it.
- Kea has two "Enabled" options. The service one starts DHCP; the High Availability one waits for a peer. I had them the wrong way round at first.
- Order matters: a DHCP reservation needs its subnet to exist first.

## Next steps

- Finish the WireGuard client to a commercial VPN: the handshake is up; gateway, NAT and LAN rules remain.
- Add VLANs once a managed switch is in place.
- Add Suricata intrusion detection and send firewall logs to Wazuh.

Related: [Talos Kubernetes Home Lab](https://github.com/Alistairc314/Talos-Kubernetes-Home-Lab)
