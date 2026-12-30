# The ports sing-box listens on. They are defined once, in ports.nix next to
# this file, and reach here when the templates are built (hack/build.sh).
fun value =>
  {
    self_dns = value.self_dns_port,
    tproxy = value.tproxy_port,
    # WAN-side ShadowTLS inbound for clients outside, see inbounds.ncl.
    # 0 disables it.
    shadowtls = value.shadowtls_port,
    # The ShadowTLS inbound for the NetBird peers, see inbounds.ncl.
    # 0 disables it.
    shadowtls_netbird = value.shadowtls_netbird_port,
    # A socks and http proxy on the router itself, see inbounds.ncl.
    mixed = value.mixed_port,
  }
