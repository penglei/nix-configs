# The router's TLS entry point: one nginx port on which services publish
# their paths. The ISP blocks inbound 80/443, so the port is a custom one and
# the Let's Encrypt certificate is proven over DNS.
#
# A service that wants to be reachable from outside adds to
# `services.nginx.virtualHosts.${config.entry.domain}` and nothing else. The
# listener, the certificate and the firewall rule are decided here.
{ lib, config, ... }:

let
  cfg = config.entry;
  secret = name: config.sops.secrets."netbird/${name}".path;
in
{
  options.entry = with lib; {
    domain = mkOption {
      type = types.str;
      description = "Name the entry point is served under, and the certificate is issued for.";
    };
    port = mkOption { type = types.port; };
  };

  config = {
    entry.domain = "pltt.ybyte.org";
    entry.port = 21529;

    # The domain is hosted at DNSPod, reached through the Tencent Cloud API;
    # the credentials are the two TENCENTCLOUD_* variables lego reads. The
    # certificate services run as the acme user and read the file themselves.
    sops-keys = [ "netbird/acme-credentials" ];
    sops.secrets."netbird/acme-credentials".owner = "acme";
    security.acme = {
      acceptTerms = true;
      defaults.email = "lambit@qq.com";
      certs.${cfg.domain} = {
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

    services.nginx = {
      enable = true;
      # The ssl settings are only emitted for a vhost marked as SSL.
      virtualHosts.${cfg.domain} = {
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
        useACMEHost = cfg.domain;
      };
    };

    networking.firewall.allowedTCPPorts = [ cfg.port ];
  };
}
