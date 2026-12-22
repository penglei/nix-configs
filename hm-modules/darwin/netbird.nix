# NetBird client (CLI only). The daemon has to run as root, so its launchd
# service is installed by hand, once, from ./netbird.plist:
#
#   sudo cp hm-modules/darwin/netbird.plist /Library/LaunchDaemons/netbird.plist
#   sudo launchctl bootstrap system /Library/LaunchDaemons/netbird.plist
#   netbird up --management-url https://vnet.ybyte.org:6443
#
# To reinstall after changing the plist, or to stop the daemon:
# `sudo launchctl bootout system/netbird` first (then bootstrap again).
#
# `netbird up` prompts for a setup key; create a one-off key in the dashboard
# for this. It is needed for the first login only, the daemon reconnects on
# its own afterwards, so no setup key is kept on this machine.
#
# The plist is ours rather than what `netbird service install` writes, so
# do not run that command: it would replace the plist. /nix is a separate
# volume that is mounted a few seconds into the boot, after launchd has
# already started the system's daemons, and a job whose program is missing
# at that moment is given up for good (`last exit code = 78`): KeepAlive,
# StartInterval and `launchctl kickstart` do not make launchd try again. So
# the job starts /bin/sh, which is on the system volume and always there,
# and that waits for the binary before exec'ing it.
#
# The plist names the binary through the profile's symlink. After an
# upgrade of the netbird package, check that it still resolves with
# `realpath ~/.nix-profile/bin/netbird`.
#
# nixpkgs moves the default socket to /var/run/netbird/sock and the default
# log file to /var/log/netbird/client.log. Both directories are created by the
# NixOS module only, so here the daemon gets paths whose directory exists,
# and the CLI is pointed at the same socket.
{ ... }:

{
  home.sessionVariables.NB_DAEMON_ADDR = "unix:///var/run/netbird.sock";
}
