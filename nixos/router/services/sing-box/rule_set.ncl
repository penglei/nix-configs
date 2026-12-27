[
  {
    tag = "dns-direct",
    type = "local",
    format = "source",
    path = "rule_exts/dns-direct.json"
  },
  {
    tag = "site-proxy",
    type = "local",
    format = "source",
    path = "rule_exts/site-proxy.json"
  },
  {
    tag = "site-direct",
    type = "local",
    format = "source",
    path = "rule_exts/site-direct.json"
  },
  {
    tag = "ip-proxy",
    type = "local",
    format = "source",
    path = "rule_exts/ip-proxy.json"
  },
  {
    tag = "ip-direct",
    type = "local",
    format = "source",
    # A file on the router rather than one of the generation's: the list is
    # edited there (see ../sing-box.nix) and read again on reload.
    path = "/var/lib/sing-box/ip-direct.json"
  },

  # Compiled by hack/build.sh. The lists and chnroute are the same files that
  # nftables reads (../data), so the DNS verdict, the bypass in nftables and
  # the route rules agree on what is domestic.
  {
    tag = "china-list",
    type = "local",
    format = "binary",
    path = "rule_exts/china-list.srs",
  },
  {
    tag = "gfw-list",
    type = "local",
    format = "binary",
    path = "rule_exts/gfw-list.srs",
  },
  {
    tag = "chnroute",
    type = "local",
    format = "binary",
    path = "rule_exts/chnroute.srs",
  },
  {
    tag = "chnroute6",
    type = "local",
    format = "binary",
    path = "rule_exts/chnroute6.srs",
  },
  {
    tag = "geosite-cn",
    type = "remote",
    format = "binary",
    url = "https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs",
    http_client = "bootstrap-http"
  },
  {
    tag = "geosite-geolocation-cn",
    type = "remote",
    format = "binary",
    url = "https://github.com/SagerNet/sing-geosite/raw/refs/heads/rule-set/geosite-geolocation-cn.srs",
    update_interval = "2d",
    http_client = "bootstrap-http"
  },
  {
    tag = "geosite-geolocation-!cn",
    type = "remote",
    format = "binary",
    url = "https://github.com/SagerNet/sing-geosite/raw/refs/heads/rule-set/geosite-geolocation-!cn.srs",
    update_interval = "2d",
    http_client = "bootstrap-http"
  },
  {
    tag = "geosite-category-ads-all",
    type = "remote",
    format = "binary",
    url = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geosite/category-ads-all.srs",
    update_interval = "10d",
    http_client = "bootstrap-http",
  },
  # The AI services, as domains and as addresses: the collection over all
  # providers, so it also has the telemetry they share. Compiled by
  # hack/build.sh from ../data/site-ai.json without the process rules of the
  # upstream list; see there. Update the list with ../data/update.sh.
  {
    tag = "site-ai",
    type = "local",
    format = "binary",
    path = "rule_exts/site-ai.srs",
  },
]
# more rules
# https://github.com/MetaCubeX/meta-rules-dat/tree/sing
