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
    };
  };
}
