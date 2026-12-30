{ config, lib, ... }:

let
  address = config.sops.placeholder."web/address";
  dashboard = "http://127.0.0.1:${toString config.sing-box-gateway.dashboardPort}";
  magpiePort = 8080;
  device = "sys-subsystem-net-devices-wt0.device";
  # Keep the two applications on separate origins. The dashboard API allows
  # cross-origin requests by default; do not pass that policy through nginx.
  privateSite = ''
    if ($host != $server_addr) { return 421; }
    if ($request_origin != "http://$http_host") { return 403; }
    add_header Referrer-Policy no-referrer always;
    add_header X-Frame-Options DENY always;
    access_log off;
  '';
in
{
  sing-box-gateway.dashboardPort = 18587;

  sops.secrets."web/address".sopsFile = ../../secrets/cloud-dev.yaml;
  sops.templates."netbird-web.conf" = {
    owner = config.services.nginx.user;
    mode = "0400";
    restartUnits = [ "nginx.service" ];
    content = ''
      map $http_origin $request_origin {
        default $http_origin;
        "" "http://$http_host";
      }

      server {
        listen ${address}:80;
        ${privateSite}
        # Cookies are shared across ports; never forward Magpie credentials
        # to the dashboard or its API.
        proxy_set_header Cookie "";
        proxy_set_header Authorization "";
        proxy_set_header Connection "";
        proxy_hide_header Access-Control-Allow-Origin;
        location = / { return 302 /sing-box/; }
        location = /sing-box { return 302 /sing-box/; }
        location /sing-box/ {
          proxy_pass ${dashboard}/dashboard/;
        }
        # gRPC-Web uses an absolute path and long-lived streaming responses.
        location /daemon.StartedService/ {
          proxy_pass ${dashboard};
          proxy_http_version 1.1;
          proxy_buffering off;
          proxy_read_timeout 1h;
        }
        location = /magpie { return 302 http://$server_addr:${toString magpiePort}/; }
        location = /magpie/ { return 302 http://$server_addr:${toString magpiePort}/; }
        location / { return 404; }
      }

      server {
        listen ${address}:${toString magpiePort};
        ${privateSite}
        # Login URLs can contain a key. Don't log request lines on errors either.
        error_log /dev/null;
        location / {
          proxy_pass http://127.0.0.1:1300;
          proxy_http_version 1.1;
          proxy_set_header Host $http_host;
          proxy_set_header X-Forwarded-Host $http_host;
          proxy_set_header X-Forwarded-For $remote_addr;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_set_header Upgrade $http_upgrade;
          proxy_set_header Connection $connection_upgrade;
          proxy_buffering off;
          proxy_request_buffering off;
          proxy_read_timeout 1h;
        }
      }
    '';
  };

  services.nginx = {
    enable = true;
    serverTokens = false;
    appendHttpConfig = ''
      include ${config.sops.templates."netbird-web.conf".path};
    '';
  };
  systemd.services.nginx = {
    after = [
      device
      "netbird.service"
      "sing-box-gateway.service"
    ];
    bindsTo = [ device ];
    wantedBy = [ device ];
    # NetBird can create the link before it assigns the address. nginx retries
    # every 10s; allow retries throughout a long reconnect, never bind wildcard.
    startLimitBurst = 10;
    serviceConfig.RestrictNetworkInterfaces = [
      "lo"
      "wt0"
    ];
  };

  # Optional handover of the existing Magpie API proxy. Stop and remove only
  # the caddy project from sysg before enabling this; both use the same sockets.
  # Absolute strings keep the live files out of the Nix store.
  services.caddy = {
    enable = false;
    configFile = "/data/services/caddy/Caddyfile";
    environmentFile = "/data/services/magpie/gateway-key.env";
    enableReload = false; # The existing Caddyfile disables the admin API.
  };
  systemd.services.caddy = lib.mkIf config.services.caddy.enable {
    after = [
      device
      "netbird.service"
    ];
    bindsTo = [ device ];
    wantedBy = [ device ];
    serviceConfig = {
      # The upstream unit grants network administration and privileged bind.
      # This proxy needs neither, and its input files are user-managed.
      AmbientCapabilities = "";
      CapabilityBoundingSet = "";
      RestartPreventExitStatus = lib.mkForce "";
      RestartSec = lib.mkForce "10s";
    };
    startLimitIntervalSec = lib.mkForce 60;
  };
}
