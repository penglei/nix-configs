fun value =>
let lib = import "./lib.ncl" in
let addr = (import "addr.ncl") value in
let LoIPv4 = { listen | default = "127.0.0.1", .. } in
let self_dns_servers =
  (lib.case (addr.self_dns > 0))
    [
      {
        tag = "in-dnsserver(%{listen})",
        type = "direct",
        network = "udp",
        listen | String,
        listen_port = addr.self_dns,

        #why override, for matching by route rule?
        #override_address = "1.0.0.1",
        #override_port = 53, #TODO

        # udp_timeout = "1m",
      } | LoIPv4
    ]
in
let local_mixed_servers = [
  {
    tag = "mixed-proxy",
    type = "mixed", #socks4, socks4a, socks5, http proxy
    listen | default = "::1",
    listen_port = addr.mixed,
  }
]
in
let tproxy_servers =
  lib.case
    (addr.tproxy > 0)
    [
      # #tproxy, redirect 是两种不同的实现透明代理的方式，
      # 在Linux上推荐tproxy，redirect 内部基于nat实现，不推荐。
      # macOS只支持redirect。
      # { type = "redirect" },
      {
        type = "tproxy",
        network = "tcp",
        # listen | default = "0.0.0.0",
        listen_port = addr.tproxy,
      } | LoIPv4,
      {
        type = "tproxy",
        network = "udp",
        # listen | default = "0.0.0.0",
        listen_port = addr.tproxy,
      } | LoIPv4,
    ]
in
let all_ipv4_servers = tproxy_servers @ self_dns_servers
in
let all_ipv6_servers =
  (
    std.array.map
      (fun s => s & { listen | force = "::1" })
      all_ipv4_servers
  )
  @ local_mixed_servers
in
# For clients outside: they reach the WAN address (by its DDNS name) on this
# port. Same protocol pair as hk-alpha (nixos/modules/sing-box-server.nix):
# ShadowTLS v3 wrapping Shadowsocks 2022, so that nothing identifying travels
# in clear and a probe sees the handshake of an ordinary HTTPS site. The
# firewall opens the port on the WAN interface only (network/firewall.nix).
let ext_servers =
  lib.case
    (addr.shadowtls > 0)
    [
      {
        tag = "in-shadowtls",
        type = "shadowtls",
        version = 3,
        listen = "::", # the WAN address changes with PPPoE, so listen on all
        listen_port = addr.shadowtls,
        detour = "shadowsocks-inner", #connections are handled, and tagged, by it
        users = [
          { password = lib.placeholder "main-password" },
        ],
        handshake = {
          # The site an unauthenticated probe is forwarded to. It must support
          # TLS 1.3; a domestic one suits the WAN address of a home line.
          server = "www.baidu.com",
          server_port = 443,
        },
        #strict_mode = true,
      },
      {
        tag = "shadowsocks-inner",
        type = "shadowsocks",
        method = "2022-blake3-aes-128-gcm",
        password = lib.placeholder "main-password",
        multiplex = {
          enabled = true,
        },
      },
    ]
in
all_ipv4_servers @ all_ipv6_servers @ ext_servers
