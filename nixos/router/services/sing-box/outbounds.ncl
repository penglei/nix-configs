# Naming:
#   select-*  entry selectors, one per traffic scenario (LAN IPv4, LAN IPv6,
#             DNS, sing-box's own downloads); route rules point at these.
#             They choose between current-line and fixed alternatives.
#   line-*    outbound paths that dial a server.
#   _dial-*   inner layers of a chained path, not meant to be selected.
#
# The proxies of a subscription, each an outbound named after the proxy, the
# selector "line-<subscription>" over them, and "line-airport", the selector
# over the subscriptions, are not written here: the service adds them from the
# subscriptions of the sops document sing-box/proxies when it starts
# (hack/merge-proxies.jq), right after current-line. At least one subscription
# is therefore needed. The same script adds "line-ai", the selector over the
# airport's nodes of the AI regions, which select-ai points at.
let lib = import "lib.ncl" in
let hk-alpha-site = {
  type = "shadowtls",
  version = 3,
  server = lib.placeholder "sing-box/hk-alpha/address",
  server_port = 443,
  password = lib.placeholder "main-password",
  tls = {
    enabled = true,
    server_name = lib.placeholder "sing-box/hk-alpha/shadowtls/server_name",
    utls = { enabled = true, fingerprint = "chrome", },
  },
}
in
let ss-wrapper = {
  type = "shadowsocks",
  method = "2022-blake3-aes-128-gcm",
  multiplex = {
    enabled = true, #复用连接，而不是每次都建新连接
  },
  password = lib.placeholder "main-password",
}
in
[
  # Scenario selectors: one per kind of traffic, each choosing between the
  # current line (current-line) and the lines that scenario needs as fixed
  # alternatives. New lines go into current-line only.
  {
    #internal bootstrap proxy, e.g. download rule_set from github
    tag = "select-bootstrap",
    type = "selector",
    outbounds = [
      "current-line",
      "line-hk-alpha-via-airport",
    ],
    default = "line-hk-alpha-via-airport",
  },
  {
    tag = "select-dns",
    type = "selector",
    outbounds = [
      "current-line",
      "line-hk-alpha-via-airport",
    ],
    default = "line-hk-alpha-via-airport",
  },
  {
    tag = "select-ipv4",
    type = "selector",
    outbounds = [
      "current-line",
    ],
    default = "current-line",
    interrupt_exist_connections = false,
  },
  {
    tag = "select-ipv6",
    type = "selector",
    outbounds = [
      "current-line",
      "line-hk-alpha-via-airport",
    ],
    default = "line-hk-alpha-via-airport",
    interrupt_exist_connections = false,
  },
  # AI services, sent through the nodes of the regions that serve them: the
  # AI regions of the airport (see hack/merge-proxies.jq), the first Japan
  # node by default. The current line stays as the alternative.
  {
    tag = "select-ai",
    type = "selector",
    outbounds = [
      "line-ai",
      "current-line",
    ],
    default = "line-ai",
    interrupt_exist_connections = false,
  },
  # The hk-alpha path, for the traffic the current line does not carry: SSH
  # at present. Rules point at it the way they point at the other selectors.
  {
    tag = "select-hk-alpha",
    type = "selector",
    outbounds = [
      "current-line",
      "line-hk-alpha-via-airport",
    ],
    default = "line-hk-alpha-via-airport",
    interrupt_exist_connections = false,
  },
  # The NetBird peers' traffic, coming in by in-shadowtls-netbird. A line of
  # its own: the hysteria2 node. A peer that can reach the node directly
  # sends QUIC over NetBird, and on a relayed connection that stalls on the
  # first loss; over this inbound the peer's traffic is TCP as far as this
  # router, and QUIC only from here to the node, over the home line. The
  # current line stays as the alternative.
  {
    tag = "select-netbird",
    type = "selector",
    outbounds = [
      "line-hysteria2-node",
      "current-line",
    ],
    default = "line-hysteria2-node",
    interrupt_exist_connections = false,
  },

  # The current line, chosen by hand. Every line is listed here: the
  # hand-maintained ones and the airport. out-direct is not a line: chosen
  # here, it sends the traffic that would be proxied out unproxied, without
  # stopping the service.
  {
    tag = "current-line",
    type = "selector",
    outbounds = [
      "line-airport",
      "line-kafka-california",
      "line-kafka-cogent-calif",

      #chains
      "line-hk-alpha-via-airport",

      #hk-alpha server
      "line-hk-alpha",

      #hysteria2 node
      "line-hysteria2-node",

      #no proxy
      "out-direct",
    ],
    default = "line-airport",
    interrupt_exist_connections = false,
  },

  ##relays {
  ##debug❯ ssh -o ProxyCommand='nc -X 5 -x "[::1]:21004" %h %p' x.x.x.x uname -a
  {
    tag = "line-hk-alpha-via-airport",
    detour = "_dial-hk-alpha-via-airport",
  }
  & ss-wrapper,
  {
    tag = "_dial-hk-alpha-via-airport",
    detour = "line-airport", #the airport, and in it the proxy, chosen there
  }
  & hk-alpha-site,

  ##hk-alpha provides ipv4 only {
  (
    {
      tag = "line-hk-alpha",
      detour = "_dial-hk-alpha", # 绕道进行shadowtls包装传输
    }
    & ss-wrapper
  ),
  ({ tag = "_dial-hk-alpha" } & hk-alpha-site),
  ##}

  # VLESS + Reality + uTLS + Vision. Only the protocol shape lives here:
  # the server-specific fields (server, server_port, uuid, tls.server_name,
  # tls.reality.*) are in the "kafka-california" entry of the JSON document
  # `sing-box/proxies` in sops, and are merged into this object when the
  # service starts.
  {
    tag = "line-kafka-california",
    type = "vless",
    flow = "xtls-rprx-vision",
    tls = {
      enabled = true,
      utls = {
        enabled = true,
        fingerprint = "chrome",
      },
      reality = {
        enabled = true
      },
    },
  },

  # sops, and are merged into this object when the service starts.
  {
    tag = "line-kafka-cogent-calif",
    type = "hysteria2",
  },

  # The hysteria2 node, reached over this router's own line. Only the
  # protocol shape lives here: server, server_port, password and
  # tls.server_name are in the "hysteria2-node" entry of the JSON document
  # `sing-box/proxies` in sops, and are merged into this object when the
  # service starts.
  {
    tag = "line-hysteria2-node",
    type = "hysteria2",
  },

  #direct reference
  {
    tag = "out-direct",
    type = "direct",
  }
]
