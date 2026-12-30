# The default rule uses the following matching logic:
# (domain || domain_suffix || domain_keyword || domain_regex || geosite || geoip || ip_cidr || ip_is_private) &&
# (port || port_range) &&
# (source_geoip || source_ip_cidr || source_ip_is_private) &&
# (source_port || source_port_range) &&
# other fields
let proxy_rules = {
  type = "logical",
  mode = "or",
  rules = [
    #非国内域名、明确指定的域名或IP
    { rule_set = ["geosite-geolocation-!cn", "site-proxy", "ip-proxy"] },
    #非国内IP。Packets with a domestic destination never get here: nftables
    #bypasses chnroute before tproxy, and this rule-set is built from the same
    #files. It matters for the inbounds that do not pass nftables.
    { rule_set = ["chnroute", "chnroute6"], invert = true },
  ],
}
in
{
  rules = [
    #Action
    #"action" field is an enum type, which can be:
    #  "route"            #default, next to outbound
    #  "reject"           #obvious
    #  "hijack-dns"       #劫持DNS请求
    #  "route-options"    #set options on the connection, e.g. override_destination
    #  "sniff"            #sniff protocol
    #  "resolve"          #resolve request destination from carried domain to IP addresse
    #  (to go direct, route to the outbound "out-direct" instead)
    #

    #performs protocol, domain and client sniffing
    #大部分流量都能嗅探出域名，所以其实很少需要reverse_mapping 来resolve连接的域名。
    { action = "sniff" },

    #Only hijack dns request from explicit inbounds(dns server).
    {
      type = "logical",
      mode = "and",
      rules = [
        {
          type = "logical",
          mode = "or",
          rules = [
            { inbound = "in-dnsserver(127.0.0.1)" },
            { inbound = "in-dnsserver(::1)" },
          ]
        },
        { protocol = "dns" },
      ],
      action = "hijack-dns" #The dns request will be routed by dns.route.
    },

    ###split traffic

    #clash控制面板(路由器上没必要支持):
    #   不选择直连时，全部不代理;
    #   选择“全局”代理时，全部走指定代理
    # { clash_mode = "direct", outbound = "out-direct" },
    # { clash_mode = "global", outbound = "MY-XXX-PROXY" },

    #特殊的站点、协议直连
    {
      type = "logical",
      mode = "or",
      rules = [
        {
          rule_set = [
            "site-direct",
            "ip-direct"

            # 数据源不准确，e.g. 包含了很多google的域名
            # "geoip-cn", "geosite-cn"
          ]
        },
        { protocol = ["bittorrent"] },
      ],
      outbound = "out-direct"
    },

    # The NetBird peers (in-shadowtls-netbird, handled by shadowsocks-netbird)
    # go out by their own selector, whatever the domain: the point of that
    # inbound is the line, not the split (see select-netbird).
    {
      inbound = "shadowsocks-netbird",
      outbound = "select-netbird",
    },

    #Clients coming in from outside (in-shadowtls, handled by shadowsocks-inner)
    #reached directly, and the rest is split the way the LAN's traffic is.
    {
      inbound = "shadowsocks-inner",
      ip_is_private = true,
      outbound = "out-direct",
    },

    # SSH goes by hk-alpha: the airport's nodes get no answer from some
    # servers on port 22, GitHub among them. SSH carries no domain that could
    # be matched, so it is told apart by its port alone.
    { network = "tcp", port = 22, outbound = "select-hk-alpha" },

    # AI services go by their own selector, so that a line can be set aside
    # for them later. One rule covers the LAN's IPv4 and IPv6 and the requests
    # that carry a domain: it matches the domain and the address alike.
    { rule_set = "site-ai", outbound = "select-ai" },

    # 需要按域名访问的socks5/http客户端(如ssh ProxyCommand)经mixed-proxy进来时目标不是IP，
    # 下面的 ip_version 无法匹配，所以先于ip_version规则处理，并且交给代理解析域名。
    # 这里只匹配域名规则集：chnroute/chnroute6 的 invert 规则对未解析的域名恒为真，会把国内域名也送去代理。
    # 未命中的域名不走这里，仍按 final 直连。
    # 从外部进来的连接带域名时也是一样。
    {
      inbound = ["mixed-proxy", "shadowsocks-inner"],
      rule_set = ["geosite-geolocation-!cn", "site-proxy"],
      outbound = "select-ipv4"
    },

    #代理IPv4
    {
      type = "logical",
      mode = "and",
      rules = [
        { ip_version = 4 },
        proxy_rules,
      ],
      outbound = "select-ipv4"
    },

    #代理 IPv6
    {
      type = "logical",
      mode = "and",
      rules = [
        { ip_version = 6 },
        proxy_rules,
      ],
      outbound = "select-ipv6"
    },
  ],
  final = "out-direct", #Default outbound tag. the first outbound will be used if empty.

  #默认为出站连接设置路由标记，如果设置了 `outbound.routing_mark` 设置，则不生效。
  default_mark = 666,

  #default dial `domain_resolver` field. See Dial Fields for details.
  default_domain_resolver = "cn-dns",

  #Bind outbound connections to the default NIC by default to prevent routing loops under tun.
  auto_detect_interface = true,
  #or
  ##Bind outbound connections to the specified NIC by default to prevent routing loops under tun
  #default_interface = "pppoe-wan",
}
