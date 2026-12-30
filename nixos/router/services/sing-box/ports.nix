# The ports sing-box listens on. The configuration templates take them from
# here when they are built (hack/build.sh passes them in as `value.<name>_port`),
# and so do the firewall, dnsmasq and the transparent proxy's rules.
{
  # WAN-side ShadowTLS for clients outside; 0 disables it. The clients carry
  # this number in their own configuration, so changing it means changing them
  # too. The rest of the block is for the router and the LAN only.
  shadowtls = 21000;

  # The same protocol pair (ShadowTLS v3 over Shadowsocks 2022), for the
  # NetBird peers that reach this router as 100.101.201.1: their traffic goes
  # out by the hysteria2 node (see route.ncl), where 21000 follows the
  # router's own selectors. A port of its own so that the WAN port stays
  # the only one the firewall opens, and so the two can be told apart by
  # inbound rather than by the peer's address. 0 disables it.
  shadowtls_netbird = 21005;

  # The ports only the router itself and the LAN use, in one block.
  # The transparent proxy: LAN clients and the router itself are diverted here.
  tproxy = 21001;
  # The service's own DNS, which dnsmasq forwards to.
  self_dns = 21002;
  # The dashboard and its API, on the LAN address.
  dashboard = 21003;
  # A socks and http proxy on the router, for debugging.
  mixed = 21004;
}
