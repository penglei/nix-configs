{ config, pkgs, ... }:

let
  caddyfile = ./caddy/Caddyfile;
in
{
  home.packages = [ pkgs.caddy ];

  # Keep per-machine sites in ~/.config/caddy/conf.d/ outside the Nix store.
  # After editing a site, validate the Caddyfile and restart the agent:
  #   caddy validate --config ~/.config/caddy/Caddyfile
  #   launchctl kickstart -k "gui/$(id -u)/org.nix-community.home.caddy"
  xdg.configFile."caddy/Caddyfile".source = caddyfile;

  launchd.agents.caddy = {
    enable = true;
    restartTriggers = [ caddyfile ];
    config = {
      ProgramArguments = [
        "${pkgs.caddy}/bin/caddy"
        "run"
        "--config"
        "${config.xdg.configHome}/caddy/Caddyfile"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      # The NetBird address used by a site may appear after login.
      ThrottleInterval = 15;
      ProcessType = "Background";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/caddy.log";
      StandardOutPath = "/dev/null";
    };
  };
}
