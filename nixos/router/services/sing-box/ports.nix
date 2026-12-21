# The ports sing-box listens on. The configuration templates take them from
# here when they are built (hack/build.sh passes them in as `value.<name>_port`),
# and so do the firewall, dnsmasq and the transparent proxy's rules.
{
  # WAN-side ShadowTLS for clients outside; 0 disables it. Clients carry this
  # number in their own configuration, so it is left where it is.
  shadowtls = 23491;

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
