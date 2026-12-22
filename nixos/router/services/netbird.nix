# NetBird's control plane (management, signal, relay) behind the router's TLS
# entry point (services/nginx.nix): nginx routes each request to it.
# The router is a peer too, through ../../modules/netbird-client.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # The address the control plane is reached at, and advertises to peers: its
  # own host name on the entry point's port.
  domain = "vnet.ybyte.org";
  port = config.entry.port;
  base = "https://${domain}:${toString port}";

  secret = name: config.sops.secrets."netbird/${name}".path;

  # The ports the control plane listens on, grouped by service: the service
  # itself first, then what it serves alongside. nginx forwards to them and
  # terminates TLS; nothing outside the router reaches them directly.
  ports = {
    # 10000 is NetBird's own choice: unless it is the signal service's main
    # port, the service also opens a second gRPC listener there for old agents.
    signal = 10000;
    signalMetrics = 10001;
    management = 10010;
    managementMetrics = 10011;
    relay = 10020;
    relayMetrics = 10021;
    relayHealth = 10022;
  };

  # The domain the peers' names live under.
  dnsDomain = "vnet.lan";
  # Where dnsmasq reads the address of the router's NetBird DNS server.
  dnsUpstreamFile = "/var/lib/dnsmasq/netbird-servers.conf";

  # WebSocket upstream for the entry point. management and signal each serve
  # their own /ws-proxy/ path on their gRPC port, so the browser client (a WASM
  # peer) can reach them; /relay alone belongs to the relay.
  wsProxy = port: ''
    proxy_pass http://127.0.0.1:${toString port};
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "Upgrade";
    proxy_set_header Host $host;
    proxy_read_timeout 1d;
  '';
in
{
  imports = [ ../../modules/netbird-client.nix ];

  config = {
    sops-keys = [
      "netbird/relay-auth-secret"
      "netbird/datastore-key"
      "netbird/idp-session-key"
    ];

    services.netbird.server = {
      enable = true;
      inherit domain;
      # Our own vhost: a custom port and the relay's route.
      enableNginx = false;

      # Logs in against the management service's embedded IdP; the values are
      # the ones NetBird's own install script writes to dashboard.env.
      dashboard = {
        enable = true;
        managementServer = lib.mkForce base;
        # The dashboard hardcodes "root" as the SSH dialog's default user, but
        # our peers refuse privileged logins. Patch the built JS bundle instead:
        # there is no setting for this, and --replace-fail makes a dashboard
        # upgrade that renames the string fail the build rather than silently
        # reverting to root.
        package = pkgs.netbird-dashboard.overrideAttrs (prev: {
          # The upstream derivation sets a custom installPhase string, which
          # replaces stdenv's phase function and therefore never runs the
          # postInstall hook, so append to that string instead.
          installPhase = (prev.installPhase or "") + ''
            files=$(grep -Rl '"Administrator":"root"' $out)
            if [ -z "$files" ]; then
              echo "dashboard bundle no longer contains the default SSH user" >&2
              exit 1
            fi
            for f in $files; do
              substituteInPlace "$f" \
                --replace-fail '"Administrator":"root"' '"Administrator":"penglei"'
            done
            for f in $(grep -Rl 'placeholder:"root"' $out); do
              substituteInPlace "$f" \
                --replace-fail 'placeholder:"root"' 'placeholder:"penglei"'
            done
          '';
        });
        settings = {
          AUTH_AUDIENCE = "netbird-dashboard";
          AUTH_CLIENT_ID = "netbird-dashboard";
          AUTH_AUTHORITY = "${base}/oauth2";
          AUTH_SUPPORTED_SCOPES = "openid profile email groups";
          AUTH_REDIRECT_URI = "/nb-auth";
          AUTH_SILENT_REDIRECT_URI = "/nb-silent-auth";
          USE_AUTH0 = false;
        };
      };

      management = {
        port = ports.management;
        metricsPort = ports.managementMetrics;
        # Nothing runs an agent old enough to need the port NetBird keeps
        # for them, so it stays closed.
        extraOptions = [ "--disable-legacy-port" ];
        # Peer names are <hostname>.<domain>. Only the default for the account:
        # the dashboard's setting wins and this keeps a fresh deploy consistent.
        dnsDomain = dnsDomain;
        # Unused: with the embedded IdP the management service derives its
        # OIDC endpoints from EmbeddedIdP.Issuer and skips this one.
        oidcConfigEndpoint = "${base}/.well-known/openid-configuration";
        settings = {
          Stuns = [ { Proto = "udp"; URI = "stun:${domain}:3478"; } ];
          # No coturn: peers that cannot connect directly use the relay.
          TURNConfig.Turns = [ ];
          TURNConfig.Secret._secret = secret "relay-auth-secret";
          Relay = {
            Addresses = [ "rels://${domain}:${toString port}" ];
            CredentialsTTL = "24h";
            Secret._secret = secret "relay-auth-secret";
          };
          Signal = {
            Proto = "https";
            URI = "${domain}:${toString port}";
          };
          # Only nginx reaches this port, so it is the only peer whose
          # X-Forwarded-For is believed (the default trusts everyone).
          ReverseProxy = {
            TrustedPeers = [
              "127.0.0.1/32"
              "::1/128"
            ];
          };
          DataStoreEncryptionKey._secret = secret "datastore-key";
          # Local users, no external identity provider.
          EmbeddedIdP = {
            Enabled = true;
            Issuer = "${base}/oauth2";
            SignKeyRefreshEnabled = true;
            DashboardRedirectURIs = [ "${base}/nb-auth" "${base}/nb-silent-auth" ];
            DashboardPostLogoutRedirectURIs = [ "${base}/" ];
            CLIRedirectURIs = [ "http://localhost:53000/" ];
            SessionCookieEncryptionKey._secret = secret "idp-session-key";
          };
        };
      };
    };

    # Lets `POST /api/setup` create the first owner together with a personal
    # access token. Only answers while the instance has no account.
    systemd.services.netbird-management.environment.NB_SETUP_PAT_ENABLED = "true";

    # The router itself as a peer.
    netbird-client = {
      enable = true;
      managementUrl = base;
      hostname = "router";
      environment = {
        # NetBird's DNS would manage the router's systemd-resolved.
        NB_DISABLE_DNS = "true";
      };
    };
    # The router is the routing peer that publishes the home LAN.
    services.netbird.useRoutingFeatures = "server";

    # dnsmasq resolves every name for the router and the LAN, so the peers'
    # names go to it as well, even though NetBird's DNS management is off
    # above. The client's DNS server answers only the NetBird domain and
    # listens on the client's own address, which changes when the account's
    # range is reallocated; netbird/dns-upstream.sh writes that address here
    # and dnsmasq re-reads the file on reload.
    services.dnsmasq.settings.servers-file = dnsUpstreamFile;
    systemd.services.dnsmasq.preStart = ''
      # Empty until the NetBird client is up; dnsmasq reads it when it starts.
      touch ${dnsUpstreamFile}
      chmod 0644 ${dnsUpstreamFile}
    '';
    systemd.services.netbird-dns-upstream = {
      description = "Point dnsmasq at the NetBird client's DNS server";
      after = [ "netbird.service" ];
      path = with pkgs; [ iproute2 systemd coreutils gnused ];
      serviceConfig = {
        Type = "oneshot";
        Environment = [
          "NETBIRD_IFACE=wt0"
          "NETBIRD_DNS_DOMAIN=${dnsDomain}"
          "NETBIRD_DNS_UPSTREAM_FILE=${dnsUpstreamFile}"
        ];
        ExecStart = "${pkgs.bash}/bin/bash ${./netbird/dns-upstream.sh}";
      };
    };
    # The address also changes while the client keeps running, so the check
    # repeats; it does nothing until the address differs.
    systemd.timers.netbird-dns-upstream = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitActiveSec = "1min";
        AccuracySec = "10s";
      };
    };

    # The signal service answers gRPC and WebSocket on its one port.
    services.netbird.server.signal = {
      port = ports.signal;
      metricsPort = ports.signalMetrics;
    };

    services.netbird.relay = {
      enable = true;
      settings = {
        listen-address = ":${toString ports.relay}";
        exposed-address = "rels://${domain}:${toString port}";
        # The health check answers /health; the metrics port serves /metrics.
        health-listen-address = ":${toString ports.relayHealth}";
        metrics-port = ports.relayMetrics;
        enable-stun = true;
        # STUN's standard port: peers learn their public address through it.
        stun-ports = [ 3478 ];
      };
      authSecretFile = secret "relay-auth-secret";
    };

    # The entry point owns the listener and the certificate (nginx.nix).
    entry.hosts.${domain} = { };
    services.nginx.virtualHosts.${domain} = {
      # Everything not matched below is the dashboard's static files.
      root = config.services.netbird.server.dashboard.finalDrv;
      # gRPC and the relay keep their connections open for days.
      extraConfig = ''
        client_header_timeout 1d;
        client_body_timeout 1d;
      '';
      # Paths like /nb-auth that the login redirects to exist only in the
      # dashboard's JavaScript, so unknown paths fall back to its entry page.
      locations = {
        "/".tryFiles = "$uri $uri.html $uri/ /index.html";
        # Plain HTTP upstreams, TLS ends here.
        "= /ws-proxy/management".extraConfig = wsProxy ports.management;
        "= /ws-proxy/signal".extraConfig = wsProxy ports.signal;
        "= /relay".extraConfig = wsProxy ports.relay;
        "~ ^/signalexchange\\.SignalExchange/".extraConfig = ''
          grpc_pass grpc://127.0.0.1:${toString ports.signal};
          grpc_read_timeout 1d;
          grpc_send_timeout 1d;
          grpc_socket_keepalive on;
        '';
        "~ ^/management\\.ManagementService/".extraConfig = ''
          grpc_pass grpc://127.0.0.1:${toString ports.management};
          grpc_read_timeout 1d;
          grpc_send_timeout 1d;
          grpc_socket_keepalive on;
        '';
        "~ ^/(api|oauth2)/".extraConfig = ''
          proxy_pass http://127.0.0.1:${toString ports.management};
          proxy_set_header Host $host;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        '';
      };
    };

    # The relay's STUN port; peers reach everything else through the entry
    # point's TCP port.
    networking.firewall.allowedUDPPorts = [ 3478 ];
  };
}
