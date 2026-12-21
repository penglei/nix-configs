# NetBird client (CLI only), following the manual binary install steps of
# https://docs.netbird.io/get-started/install/macos. The daemon has to run as
# root, so its launchd service is installed by hand, once:
#
#   sudo ~/.nix-profile/bin/netbird service install \
#     --daemon-addr unix:///var/run/netbird.sock --log-file /Library/Logs/netbird.log
#   sudo ~/.nix-profile/bin/netbird service start
#   netbird up --management-url https://vnet.ybyte.org:6443
#
# `netbird up` prompts for a setup key; create a one-off key in the dashboard
# for this. It is needed for the first login only, the daemon reconnects on
# its own afterwards, so no setup key is kept on this machine. To stop:
# `sudo netbird service stop`.
#
# The installed plist records the binary path as it was at install time. After
# an upgrade of the netbird package, check it with
# `sudo plutil -p /Library/LaunchDaemons/netbird.plist` and install again if
# it no longer matches `realpath ~/.nix-profile/bin/netbird`.
#
# nixpkgs moves the default socket to /var/run/netbird/sock and the default
# log file to /var/log/netbird/client.log. Both directories are created by the
# NixOS module only, so here the daemon gets paths whose directory exists,
# and the CLI is pointed at the same socket.
{ ... }:

{
  home.sessionVariables.NB_DAEMON_ADDR = "unix:///var/run/netbird.sock";
}
