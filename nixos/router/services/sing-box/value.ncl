{
  china_dns | default = "120.53.53.53",
  gateway_addr | default = "0.0.0.0", #netaddr.ipv4.gateway
  # Store path of pkgs.sing-box-dashboard; empty makes the `api` service
  # download the dashboard from GitHub instead.
  dashboard_path | default = "",
  # The ports sing-box listens on, from ports.nix next to this file.
  shadowtls_port | Number,
  dashboard_port | Number,
  tproxy_port | Number,
  self_dns_port | Number,
  mixed_port | Number,
}
