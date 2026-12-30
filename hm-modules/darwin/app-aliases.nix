{
  config,
  lib,
  pkgs,
  ...
}:

let
  apps = pkgs.buildEnv {
    name = "home-manager-applications";
    paths = config.home.packages;
  };
in
{

  #Not so good: after updating pkgs.tart, you need to refresh the shell to use it.
  # home.sessionPath = [ "${pkgs.tart}/Applications/tart.app/Contents/MacOS" ];

  # Home-manager does not link installed applications to the user environment. This means apps will not show up
  # in spotlight, and when launched through the dock they come with a terminal window. This is a workaround.
  # Upstream issue: https://github.com/nix-community/home-manager/issues/1341
  #
  # We deliberately keep a Finder-style alias for every app directly in ~/Applications (not only in
  # "Home Manager Apps") so Spotlight / LaunchServices see them under ~/Applications/<App>.app.
  #
  # The alias is written by mkalias.py through the Foundation bookmark API instead of an AppleScript
  # that drives Finder. Driving Finder needs an Automation (TCC) grant for whatever terminal runs the
  # activation, and in an unattended session (Orca agent, SSH) the prompt is never answered:
  #   266:318: execution error: Finder got an error: AppleEvent timed out. (-1712)
  # The result is the same kind of file Finder's own "Make Alias" produces.

  home.file.".local/share/home-manager/mkalias.py".source = ./mkalias.py;

  home.activation.CreateUserApplicationAlias = lib.hm.dag.entryAfter [ "writeBoundary" ] ''

    echo "[Darwin]---------------------------------------------"
    ls ${apps}/Applications
    echo "[Darwin]---------------------------------------------"
    echo "[Darwin] Make application alias to ~/Applications" >&2

    appliation_alias_dir="$HOME/Applications"
    mkalias="$HOME/.local/share/home-manager/mkalias.py"

    find $appliation_alias_dir -maxdepth 1 -type f -name '*.app' -delete

    $DRY_RUN_CMD  find ${apps}/Applications -type l -exec readlink -f '{}' + |
        while read app; do

            app_name="$(basename "$app")"
            if [[ -e "$appliation_alias_dir/$app_name" ]]; then
              rm -rf "$appliation_alias_dir/$app_name"
            fi

            # Spotlight does not recognize symlinks, it will ignore directory linked to the applications folder.
            # It does understand alias files, which is what mkalias.py writes (a com.apple.alias-file that
            # LaunchServices resolves to the bundle). No Finder, no AppleEvents, no TCC prompt.
            /usr/bin/python3 "$mkalias" "$app" "$appliation_alias_dir/$app_name"
        done

    # Delete the directory link
    echo removing the link file 'Applications/Home Manager Apps'

    if [ -d $HOME/Applications/Home\ Manager\ Apps ]; then
      $DRY_RUN_CMD rm -rf $HOME/Applications/Home\ Manager\ Apps
    fi
  '';
}
