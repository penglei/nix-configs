{
  value | not_exported = (import "./value.ncl"), #dynamic input value
  dns = (import "./dns.ncl") value,
  inbounds = (import "./inbounds.ncl") value,
  outbounds = import "./outbounds.ncl",
  # sing-box 1.14 replaced rule-set `download_detour` with http clients
  # (`download_detour` is fatal on 1.15 and removed in 1.16).
  http_clients = [
    {
      tag = "bootstrap-http",
      detour = "select-bootstrap",
    }
  ],
  route = import "./route.ncl",
  route.rule_set = import "./rule_set.ncl",
  experimental = import "./experimental.ncl",
  services = (import "./services.ncl") value,
  log = {
    timestamp = true,
    level = "info", #"trace",
  },
}
