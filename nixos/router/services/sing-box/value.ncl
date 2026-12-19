{
  china_dns | default = "120.53.53.53",
  gateway_addr | default = "0.0.0.0", #netaddr.ipv4.gateway
  # Store path of pkgs.sing-box-dashboard; empty makes the `api` service
  # download the dashboard from GitHub instead.
  dashboard_path | default = "",
}
