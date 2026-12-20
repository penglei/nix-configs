#❯ dig ipv6.google.com AAAA @127.0.0.1 -p 29753
#❯ dig +noedns +qr +retry=0 @127.0.0.1 -p 29753 www.google.com

##chinese mainland
#❯ dig +subnet=222.210.108.0/24 @127.0.0.1 -p 29753 www.qq.com
#❯ dig +tcp +subnet=222.210.108.0/24 @9.9.9.9 www.qq.com
##abroad
#❯ dig +tcp +subnet=49.51.199.0/24 @9.9.9.9 www.qq.com
#❯ dig +subnet=49.51.199.0/24 @127.0.0.1 -p 29753 www.qq.com

#google-dns ecs description: https://developers.google.com/speed/public-dns/docs/ecs
#> Note: ECS responses MUST match the ECS address family, address, and source prefix length of the corresponding queries.
#> If they do not, the name server does not correctly implement ECS, and Google Public DNS may not send ECS queries to it.
#The following queries have no response(in a host located in 43.135.87.0/24):
#❯ dig +subnet=222.210.108.0/20 ipv6.google.com AAAA @8.8.8.8
#> but it works on the same subnet:
#❯ dig +subnet=43.135.87.0/24 ipv6.google.com AAAA @8.8.8.8
#It's maybe that google authoriate server has rejected resolving from chinese mainland?
# But it works if subnet is ipv6:
#❯ dig +subnet=240e:39f:9:6a3a::/56 ipv6.google.com AAAA @8.8.8.8

#quad9 has no limit
#❯ dig +tcp +subnet=222.210.108.0/24 ipv6.google.com AAAA @9.9.9.9
fun value =>
  let addr = import "./addr.ncl" in
  # edns0-client-subnet, only for queries sent to a public resolver. It must not
  # be set at the dns level: sing-box creates the OPT record without a UDP size
  # (UDPsize=0 on the wire) and the ISP DNS behind cn-dns answers such queries
  # with an empty NOERROR.
  let ecs = "222.210.108.0/24" in #成都
  let dns_debug_names = ["www.qq.com", "www.baidu.com", ] in
  let _debug_client_subnet_rules = [
    #debugging edns0-subnet
    {
      type = "logical",
      mode = "and",
      rules = [
        { domain = dns_debug_names },
        { inbound = "in-dnsserver(::1)" },
      ],
      server = "abroad-dns",
    },
    {
      type = "logical",
      mode = "and",
      rules = [
        { domain = dns_debug_names },
        { inbound = "in-dnsserver(127.0.0.1)" },
      ],
      server = "cn-dns",
    },
  ]
  in
  {
    #servers是特殊的dns outbound
    servers =
      #_debug_client_subnet_rules @ #
      [
        # {
        #   tag = "cn-dns",
        #   type = "https",
        #   server = value.china_dns,
        #   server_port = 443,
        #   path = "/dns-query", #default

        #   ##Deprecated: detour to an empty direct outbound makes no sense
        #   #detour = "out-direct",
        # },
        {
          tag = "cn-dns",
          type = "udp",
          server = value.china_dns,
        },
        {
          tag = "abroad-dns",
          type = "https",
          #"dns.google", #8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844
          server = "dns.quad9.net", #9.9.9.9,149.112.112.112
          server_port = 443,
          # path = "/dns-query", #default
          domain_resolver = "cn-dns", # 建连接前resolver自身的域名需要先解析好。

          detour = "select-dns", #dns请求本身走国外
        },

        #代理内部使用的dns resolver，可提供给sing-box进程内使用，如:
        #rule resolve action 或  outbound domain_resolver 。
        #这个server tag只是一个占位符，用以表达**sing-box内部Resolver服务**，
        #任何dns rules 不得将流量转发到该server，
        #否则解析过程会形成loop。
        {
          tag = "dns-internal",
          type = "udp",
          server = "127.0.0.1",
          server_port = addr.self_dns, #必须在inbound中配置该服务。
        },
      ],
    rules = [
      # 1. 国内域名：手写的后缀、china-list（含手工补充）和 geosite 的国内列表
      {
        rule_set = ["dns-direct", "china-list", "geosite-cn", "geosite-geolocation-cn"],
        action = "route",
        server = "cn-dns",
      },
      # 2. 不在任何列表里的域名，按 chinadns-ng 的办法用 IP 判断：先用国内 dns
      # 解析，响应里有 IP 落在 chnroute 里就采用它，否则继续往下。
      # chnroute 与 nftables 放行直连用的是同一份数据（../data/chnroute.txt）。
      {
        action = "evaluate",
        server = "cn-dns",
      },
      {
        match_response = true,
        rule_set = ["chnroute", "chnroute6"],
        action = "route",
        server = "cn-dns",
      },

      # # 屏蔽广告DNS解析
      # {
      #   rule_set = "geosite-category-ads-all",
      #   action = "reject",
      #   method = "default", #reject option
      # },

      # Everything still unmatched ends up abroad, and the IPv6 lines cannot
      # reach an IPv6 destination: the airport's node answers every IPv6
      # connection with a reset in the TLS handshake. Answer AAAA with nothing
      # so clients use IPv4, instead of an address the proxy cannot connect
      # to. Rules 1 and 2 come first, so domestic domains keep their IPv6.
      {
        query_type = "AAAA",
        action = "predefined",
        rcode = "NOERROR",
      },

      # 3. 国外域名。abroad-dns 的 detour 是 select-dns，所以解析跟着当前线路走
      {
        rule_set = ["gfw-list", "site-proxy", "geosite-geolocation-!cn"],
        action = "route",
        server = "abroad-dns",
        client_subnet = ecs,
      },

      # Everything left goes to `final` (abroad-dns), so set the subnet here.
      { action = "route-options", client_subnet = ecs },
    ],

    final = "abroad-dns",

    strategy = "prefer_ipv4", #"ipv4_only"

    #Stores a reverse mapping of IP addresses after responding to a DNS query
    #in order to provide domain names when routing.
    #If we serve as a transparent proxy, routes' rule has no information about
    #request domain metadata. This option will populate the domain metadata by
    #doing reversing query from the store.
    reverse_mapping = true,

    disable_cache = false,
    cache_capacity = 50000,
  }
