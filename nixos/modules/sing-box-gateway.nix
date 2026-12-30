{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.sing-box-gateway;
  sing-box = pkgs.sing-box-prebuilt;
  python = pkgs.python3.withPackages (ps: [ ps.json5 ]);
  gateway = "${python}/bin/python3 ${./sing-box-gateway/gateway.py}";
  # Load the optional API as a second configuration in both check and run.
  # The private profile stays independent of the dashboard's store path.
  dashboard = pkgs.writeText "sing-box-dashboard.json" (
    builtins.toJSON {
      services = [
        {
          type = "api";
          tag = "api";
          listen = "127.0.0.1";
          listen_port = cfg.dashboardPort;
          dashboard = {
            enabled = true;
            path = "${pkgs.sing-box-dashboard}";
          };
        }
      ];
    }
  );
  dashboardArgs = lib.optionalString (cfg.dashboardPort != null) " -c ${dashboard}";
  prepareArgs = lib.escapeShellArgs [
    cfg.profile
    cfg.proxies
    (toString cfg.ruleSetDir)
  ];
in
{
  options.sing-box-gateway = {
    enable = lib.mkEnableOption "single-host sing-box TUN gateway";
    dashboardPort = lib.mkOption {
      type = lib.types.nullOr lib.types.port;
      default = null;
      description = "Loopback port for the dashboard and its gRPC-Web API, or null to disable both.";
    };
    profile = lib.mkOption {
      type = lib.types.str;
      description = "Runtime path to the private gateway profile (JSON5).";
    };
    proxies = lib.mkOption {
      type = lib.types.str;
      description = "Runtime path to the profile's named values and outbound fragments (JSON).";
    };
    ruleSetDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory of compiled public rule sets available to the profile.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ sing-box ];
    systemd.services.sing-box-gateway = {
      description = "sing-box gateway";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      path = [
        pkgs.iproute2
        pkgs.nftables
      ];
      preStart = ''
        # Remove plaintext left by versions that rendered into persistent state.
        rm -f "$STATE_DIRECTORY/config.json" "$STATE_DIRECTORY/config.json.tmp"
        ${gateway} prepare ${prepareArgs}
        # Parser diagnostics can contain values from the private profile.
        if ! ${lib.getExe sing-box} -D "$STATE_DIRECTORY" check -c "$RUNTIME_DIRECTORY/config.json"${dashboardArgs} >/dev/null 2>&1; then
          echo 'sing-box-gateway: configuration check failed' >&2
          exit 1
        fi
      '';
      postStart = "${gateway} start";
      # ExecStopPost runs even after a failed start. Use this instance's snapshot,
      # not the current secrets, which may already belong to the next generation.
      postStop = "${gateway} stop";
      serviceConfig = {
        ExecStart = "${lib.getExe sing-box} -D \${STATE_DIRECTORY} run -c \${RUNTIME_DIRECTORY}/config.json${dashboardArgs}";
        RuntimeDirectory = "sing-box-gateway";
        RuntimeDirectoryMode = "0700";
        StateDirectory = "sing-box-gateway"; # cache only
        StateDirectoryMode = "0700";
        UMask = "0077";
        LimitCORE = 0;
        AmbientCapabilities = [ "CAP_NET_ADMIN" ];
        CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
        Restart = "on-failure";
        RestartSec = "5s";
        # DNS interception is local to this unit; leave resolved's settings alone.
        InaccessiblePaths = [ "/run/dbus/system_bus_socket" ];
      };
    };
  };
}
