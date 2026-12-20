# A machine as a NetBird peer, registered with a setup key. The control
# plane is the router's (nixos/router/services/netbird.nix); the machine must
# trust the CA in nixos/router/services/netbird/ca.pem, see
# `security.pki.certificateFiles`.
{ lib, config, ... }:

let cfg = config.netbird-client;
in {
  options.netbird-client = with lib; {
    enable = mkEnableOption "NetBird client";

    managementUrl = mkOption { type = types.str; };

    hostname = mkOption { type = types.str; };

    setupKeyFile = mkOption {
      type = types.path;
      description = "Root-readable file holding the setup key (the `nodes` key in the dashboard).";
    };

    environment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Extra NB_* variables for the daemon and for `netbird up`.";
    };
  };

  config = lib.mkIf cfg.enable {
    # The default client: interface wt0, UDP 51820.
    services.netbird.enable = true;
    services.netbird.clients.default = {
      environment = {
        NB_MANAGEMENT_URL = cfg.managementUrl;
        NB_HOSTNAME = cfg.hostname;
      } // cfg.environment;
      login = {
        enable = true;
        inherit (cfg) setupKeyFile;
      };
    };
    # The module's login unit only gets the setup key; `netbird up` needs the
    # same environment as the daemon to find the management server.
    systemd.services.netbird-login.environment =
      config.services.netbird.clients.default.environment;
  };
}
