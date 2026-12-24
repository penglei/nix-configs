# A machine as a NetBird peer of the control plane in
# nixos/router/services/netbird.nix, behind a publicly trusted certificate.
#
# A peer registers once, by hand: run `netbird up --setup-key <key>` as root
# with a one-off key from the dashboard, in the daemon's environment
# (`systemctl show netbird -p Environment`). From then on the daemon reconnects
# on its own with the identity it keeps in its state directory, so no setup key
# is kept on the machine. It registers again only for a new disk, or after the
# peer was deleted in the dashboard.
{ lib, config, ... }:

let
  cfg = config.netbird-client;
in
{
  options.netbird-client = with lib; {
    enable = mkEnableOption "NetBird client";

    managementUrl = mkOption { type = types.str; };

    hostname = mkOption { type = types.str; };

    environment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Extra NB_* variables for the daemon.";
    };

    sshServerPort = mkOption {
      type = types.nullOr types.port;
      default = null;
      description = ''
        Port NetBird's own SSH server is reachable on. With the default (null,
        which is NetBird's port 22), enabling NetBird SSH makes the daemon
        redirect port 22 on the NetBird address to it, replacing the machine's
        own SSH server there. Another port leaves 22 alone.
        Needs a client from our fork, branch v0.85.2-dev.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # The default client: interface wt0, UDP 51820.
    services.netbird.enable = true;
    services.netbird.clients.default = {
      environment = {
        NB_MANAGEMENT_URL = cfg.managementUrl;
        NB_HOSTNAME = cfg.hostname;
      }
      // cfg.environment;
      # Written to /etc/netbird/config.d/50-nixos.json and merged into the
      # daemon's config.json before every start, so it survives re-registrations.
      # Left out when unset, so as not to override a port set by hand.
      config = lib.optionalAttrs (cfg.sshServerPort != null) {
        SSHServerPort = cfg.sshServerPort;
      };
    };
  };
}
