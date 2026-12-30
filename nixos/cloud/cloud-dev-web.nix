{
  config,
  lib,
  pkgs,
  ...
}:

let
  address = config.sops.placeholder."web/address";
  dashboard = "http://127.0.0.1:${toString config.sing-box-gateway.dashboardPort}";
  device = "sys-subsystem-net-devices-wt0.device";
  magpieWebPort = "1300";
  magpieApiPort = "3425";
  # The external supervisor still binds all addresses. Block direct Web access
  # on both IP families without reloading the host ruleset (owned in part by NetBird).
  webGuard = pkgs.writeText "magpie-web.nft" ''
    destroy table inet magpie_web
    table inet magpie_web {
      # NetBird prepends an accept rule to external input chains. Filter only
      # local destinations in prerouting so forwarded connections are untouched.
      chain prerouting {
        type filter hook prerouting priority filter; policy accept;
        iifname != "lo" tcp dport ${magpieWebPort} fib daddr type local drop
      }
    }
  '';
  dashboardHeaders = ''
    proxy_set_header Cookie "";
    proxy_set_header Authorization "";
    proxy_set_header Connection "";
    proxy_hide_header Access-Control-Allow-Origin;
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
      map $host $allowed_host {
        default 0;
        ${address} 1;
        ${config.netbird-client.hostname}.vnet.lan 1;
      }
      map $http_origin $request_origin {
        default $http_origin;
        "" "http://$http_host";
      }

      # The HTML sign-in form needs rewriting; leave JS and CSS compressed.
      map $http_accept $magpie_encoding {
        default $http_accept_encoding;
        ~*text/html "";
      }

      server {
        listen ${address}:80;
        if ($allowed_host = 0) { return 421; }
        if ($request_origin != "http://$http_host") { return 403; }
        add_header Referrer-Policy no-referrer always;
        add_header X-Frame-Options DENY always;
        access_log off;

        location = / { return 302 /sing-box/; }
        location = /sing-box { return 302 /sing-box/; }
        location /sing-box/ {
          ${dashboardHeaders}
          proxy_pass ${dashboard}/dashboard/;
        }
        # gRPC-Web uses an absolute path and long-lived streaming responses.
        location /daemon.StartedService/ {
          ${dashboardHeaders}
          proxy_pass ${dashboard};
          proxy_http_version 1.1;
          proxy_buffering off;
          proxy_read_timeout 1h;
        }

        # Magpie uses relative assets and API calls. Keep the trailing slash,
        # including for sign-in links, and scope its redirects and cookies here.
        location = /magpie { return 302 /magpie/$is_args$args; }
        location /magpie/ {
          # Login URLs can contain a key. Suppress request lines on errors too.
          error_log /dev/null;
          # no-referrer turns the Origin of a browser form POST into "null".
          # Send only the origin, never the path or a login query string.
          add_header Referrer-Policy strict-origin always;
          add_header X-Frame-Options DENY always;
          proxy_pass http://127.0.0.1:${magpieWebPort}/;
          proxy_set_header Accept-Encoding $magpie_encoding;
          sub_filter 'action="/_magpie/sign-in"' 'action="/magpie/_magpie/sign-in"';
          proxy_redirect / /magpie/;
          proxy_cookie_path / /magpie/;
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
        location / { return 404; }
      }

      # Preserve client Authorization and API-key headers. Magpie's tunnel mode
      # uses forwarding headers to distinguish remote callers from local ones.
      server {
        listen ${address}:${magpieApiPort};
        if ($allowed_host = 0) { return 421; }
        if ($request_origin != "http://$http_host") { return 403; }
        access_log off;
        error_log /dev/null;
        client_max_body_size 0;

        location / {
          proxy_pass http://127.0.0.1:${magpieApiPort};
          proxy_http_version 1.1;
          proxy_set_header Host $host;
          proxy_set_header X-Forwarded-Host $http_host;
          proxy_set_header X-Forwarded-For $remote_addr;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header Forwarded "";
          proxy_set_header Cookie "";
          proxy_hide_header Set-Cookie;
          proxy_set_header Upgrade $http_upgrade;
          proxy_set_header Connection $connection_upgrade;
          proxy_request_buffering off;
          proxy_buffering off;
          proxy_read_timeout 1h;
          proxy_send_timeout 1h;
        }
      }
    '';
  };

  systemd.services.magpie-web-guard = {
    description = "Restrict the Magpie Web upstream to local connections";
    wantedBy = [ "multi-user.target" ];
    after = [ "nftables.service" ];
    partOf = [ "nftables.service" ];
    before = [
      "nginx.service"
      "systemd-user-sessions.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe pkgs.nftables} -f ${webGuard}";
      ExecStop = "${lib.getExe pkgs.nftables} destroy table inet magpie_web";
    };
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
}
