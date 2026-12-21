#❯ dig ipv6.google.com AAAA @127.0.0.1 -p 21002
#❯ dig +noedns +qr +retry=0 @127.0.0.1 -p 21002 www.google.com
fun value =>
  let addr = (import "./addr.ncl") value in
  # No client_subnet is sent to abroad-dns. sing-box only takes a fixed
  # address there, and the place that matters for a domain resolved abroad is
  # the proxy's exit, which changes with the line. Without it the resolver
  # locates the client by the address the query comes from, i.e. the exit.
  {
    #servers是特殊的dns outbound
    servers = [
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
      # 1. 广告域名：在列表里的域名拒绝解析，国内的和国外的一样处理，所以排在
      # 最前面。列表是远程的 geosite-category-ads-all，走 bootstrap-http 下载。
      {
        rule_set = "geosite-category-ads-all",
        action = "reject",
        method = "default", # 回 REFUSED；改成 "drop" 则不应答
      },
      # 2. 国内域名：手写的后缀、china-list（含手工补充）和 geosite 的国内列表
      {
        rule_set = ["dns-direct", "china-list", "geosite-cn", "geosite-geolocation-cn"],
        action = "route",
        server = "cn-dns",
      },
      # 3. 国外域名直接去国外解析，不先问国内 dns，否则每个国外域名都会先以
      # 明文发给运营商一次。abroad-dns 的 detour 是 select-dns，所以解析跟着
      # 当前线路走。
      # 国外域名不返回 IPv6：机场节点连 Cloudflare 的 IPv6 目标时，TLS 握手
      # 一开始连接就被对端关闭。回一个空应答，让客户端用 IPv4，而不是拿到一
      # 个代理连不上的地址。国内域名走不到这条规则，保留 IPv6。
      # HTTPS 记录也要回空：iOS 会查询它，并直接用其中的 ipv6hint 连 IPv6，
      # 不需要 AAAA。
      # AAAA 的规则要排在路由规则之前，否则 AAAA 查询先被路由到 abroad-dns。
      {
        rule_set = ["gfw-list", "site-proxy", "geosite-geolocation-!cn"],
        query_type = ["AAAA", "HTTPS"],
        action = "predefined",
        rcode = "NOERROR",
      },
      {
        rule_set = ["gfw-list", "site-proxy", "geosite-geolocation-!cn"],
        action = "route",
        server = "abroad-dns",
      },

      # 4. 不在任何列表里的域名，按 chinadns-ng 的办法用 IP 判断：先用国内 dns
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

      # Everything still unmatched ends up abroad, and those domains get no IPv6
      # or HTTPS record either, for the reason given above.
      {
        query_type = ["AAAA", "HTTPS"],
        action = "predefined",
        rcode = "NOERROR",
      },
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
