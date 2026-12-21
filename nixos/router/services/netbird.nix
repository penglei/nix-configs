# NetBird's control plane (management, signal, relay) behind one TLS port.
# The ISP blocks inbound 80/443, so everything is multiplexed on 21529 with a
# Let's Encrypt certificate proven over DNS (security.acme below).
# The router is a peer too, through ../../modules/netbird-client.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.netbird;
  inherit (cfg) domain port;

  secret = name: config.sops.secrets."netbird/${name}".path;
  base = "https://${domain}:${toString port}";

  # Management and signal listen on loopback in the clear; nginx terminates TLS.
  mgmtPort = config.services.netbird.server.management.port;
  # The signal service serves gRPC on this fixed "legacy" port; its own
  # --port (8012) speaks WebSocket and does not answer gRPC clients properly.
  signalGrpcPort = 10000;
  relayPort = 33080;

  # The domain the peers' names live under.
  dnsDomain = "vnet.lan";
  # Where dnsmasq reads the address of the router's NetBird DNS server.
  dnsUpstreamFile = "/var/lib/dnsmasq/netbird-servers.conf";
in
{
  imports = [ ../../modules/netbird-client.nix ];

  options.netbird = with lib; {
    domain = mkOption { type = types.str; };
    port = mkOption { type = types.port; };
  };

  config = {
    netbird.domain = "pltt.ybyte.org";
    netbird.port = 21529;

    sops-keys = [
      "netbird/acme-credentials"
      "netbird/relay-auth-secret"
      "netbird/datastore-key"
      "netbird/idp-session-key"
      "netbird/setup-key"
    ];

    # The domain is hosted at DNSPod, reached through the Tencent Cloud API;
    # the credentials are the two TENCENTCLOUD_* variables lego reads. The
    # certificate services run as the acme user and read the file themselves.
    security.acme = {
      acceptTerms = true;
      defaults.email = "lambit@qq.com";
      certs.${domain} = {
        dnsProvider = "tencentcloud";
        environmentFile = secret "acme-credentials";
        # lego asks the system's resolvers about the challenge name before it
        # creates the record. "No such name" is then cached for the zone's
        # 180 s minimum, longer than lego waits, so the lookup never turns
        # positive; Let's Encrypt verifies against the authoritative servers
        # itself, and lego still checks those.
        extraLegoFlags = [ "--dns.propagation.disable-rns" ];
        # nginx runs as its own user and reads the key.
        group = "nginx";
        reloadServices = [ "nginx.service" ];
      };
    };
    sops.secrets."netbird/acme-credentials".owner = "acme";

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
      setupKeyFile = secret "setup-key";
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

    services.netbird.relay = {
      enable = true;
      settings = {
        listen-address = ":${toString relayPort}";
        exposed-address = "rels://${domain}:${toString port}";
        enable-stun = true;
        stun-ports = [ 3478 ];
      };
      authSecretFile = secret "relay-auth-secret";
    };

    services.nginx = {
      enable = true;
      virtualHosts.${domain} = {
        # The ssl settings are only emitted for a vhost marked as SSL.
        onlySSL = true;
        http3 = false;
        listen = [
          {
            addr = "0.0.0.0";
            port = cfg.port;
            ssl = true;
          }
          {
            addr = "[::]";
            port = cfg.port;
            ssl = true;
          }
        ];
        useACMEHost = domain;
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
          # The relay's WebSocket; plain HTTP upstream, TLS ends here.
          "~ ^/(relay|ws-proxy/)".extraConfig = ''
            proxy_pass http://127.0.0.1:${toString relayPort};
            proxy_http_version 1.1;
            proxy_set_header Upgrade $http_upgrade;
            proxy_set_header Connection "Upgrade";
            proxy_set_header Host $host;
            proxy_read_timeout 1d;
          '';
          "~ ^/signalexchange\\.SignalExchange/".extraConfig = ''
            grpc_pass grpc://127.0.0.1:${toString signalGrpcPort};
            grpc_read_timeout 1d;
            grpc_send_timeout 1d;
            grpc_socket_keepalive on;
          '';
          "~ ^/management\\.ManagementService/".extraConfig = ''
            grpc_pass grpc://127.0.0.1:${toString mgmtPort};
            grpc_read_timeout 1d;
            grpc_send_timeout 1d;
            grpc_socket_keepalive on;
          '';
          "~ ^/(api|oauth2)/".extraConfig = ''
            proxy_pass http://127.0.0.1:${toString mgmtPort};
            proxy_set_header Host $host;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          '';
        };
      };
    };

    networking.firewall = {
      allowedTCPPorts = [ cfg.port ];
      allowedUDPPorts = [ 3478 ];
    };
  };
}
