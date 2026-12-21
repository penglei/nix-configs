# The `api` service serves the gRPC-Web API used by sing-box-dashboard and
# hosts its static files under /dashboard/. The dashboard comes from the Nix
# store, so there is no `.etag` file and sing-box treats it as user-provided:
# it never downloads updates.
fun value =>
[
  {
    tag = "api",
    type = "api",
    listen = "%{value.gateway_addr}",
    listen_port = value.dashboard_port,
    dashboard = {
      enabled = true,
      path = "%{value.dashboard_path}",
    },
  }
]
