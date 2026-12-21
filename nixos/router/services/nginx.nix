# The router's entry points, split by how they are reached:
#
# - A TLS port (6443), on which services are told apart by their host name,
#   each at the root of its own name. The ISP blocks inbound 80/443, so the
#   port is a custom one.
# - Plain HTTP on 80 for any host name, for the LAN only: pages of the LAN
#   services under their own path. The firewall keeps it from the WAN whatever
#   the ISP does with the port.
#
# A service takes a host name here (`entry.hosts`) and adds to
# `services.nginx.virtualHosts.<name>` what it serves there; the pages on 80
# go into the vhost named `_`. The listener, the certificate and the firewall
# rule are decided here.
{ lib, config, ... }:

let
  cfg = config.entry;
  secret = name: config.sops.secrets."netbird/${name}".path;
in
{
  options.entry = with lib; {
    port = mkOption {
      type = types.port;
      description = "The port the entry point is reached on from outside.";
    };
    lanHttpPort = mkOption {
      type = types.port;
      default = 80;
      description = "The plain HTTP port the LAN reaches the services' pages on; it is closed to the WAN.";
    };
    hosts = mkOption {
      type = types.attrsOf (types.submodule {
        options.port = mkOption {
          type = types.port;
          default = cfg.port;
          description = "Port this host is served on; the entry point's unless it says otherwise.";
        };
      });
      default = { };
      description = "Host names the entry point serves, and the certificate covers.";
    };
  };

  config = {
    entry.port = 6443;

    # One certificate for every name: a wildcard, which Let's Encrypt only
    # issues over DNS. The zone is hosted at DNSPod, reached through the
    # Tencent Cloud API; the credentials are the two TENCENTCLOUD_* variables
    # lego reads. The certificate services run as the acme user and read the
    # file themselves.
    sops-keys = [ "netbird/acme-credentials" ];
    sops.secrets."netbird/acme-credentials".owner = "acme";
    security.acme = {
      acceptTerms = true;
      defaults.email = "lambit@qq.com";
      # A wildcard covers the third-level names but neither the zone's own
      # name nor a fourth level, so the zone's name is listed as well.
      certs."ybyte.org" = {
        domain = "ybyte.org";
        extraDomainNames = [ "*.ybyte.org" ];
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
      virtualHosts = {
        # The vhost every name on the plain port lands in.
        "_" = {
          default = true;
          onlySSL = false;
          listen = [
            {
              addr = "0.0.0.0";
              port = cfg.lanHttpPort;
            }
            {
              addr = "[::]";
              port = cfg.lanHttpPort;
            }
          ];
        };
      } // lib.mapAttrs (name: host: {
        # The ssl settings are only emitted for a vhost marked as SSL.
        onlySSL = true;
        http3 = false;
        listen = [
          {
            addr = "0.0.0.0";
            inherit (host) port;
            ssl = true;
          }
          {
            addr = "[::]";
            inherit (host) port;
            ssl = true;
          }
        ];
        useACMEHost = "ybyte.org";
      }) cfg.hosts;
    };

    networking.firewall.allowedTCPPorts = lib.unique (lib.mapAttrsToList (_: host: host.port) cfg.hosts);
  };
}
