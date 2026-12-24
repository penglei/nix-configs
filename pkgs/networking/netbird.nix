# nixpkgs pins NetBird to 0.82.0. Every component (client, management, signal,
# relay, proxy, combined) is built from the same derivation, `netbird`, so
# replacing its source and module hash upgrades all of them together. The
# dashboard is a separate release and is upgraded on its own.
#
# Versions and hashes are the ones upstream nixpkgs carries for these releases.
# netbird-ui (the desktop client) is left alone(we needn't it).
{
  lib,
  fetchFromGitHub,
  stdenv,
}:

let
  version = "0.85.2";

  # The source is our fork rather than the upstream tag: branch v0.85.2-dev is
  # v0.85.2 plus two changes, for every platform.
  # - The client keeps control-plane reconnects on the routing table's path on
  #   macOS. Without it the client never reconnects on a network that reaches
  #   the control plane only through another VPN.
  # - NetBird SSH can be served on a port of its own (`netbird up
  #   --ssh-server-port`), so it need not take over port 22.
  src = fetchFromGitHub {
    owner = "penglei";
    repo = "netbird";
    # Branch v0.85.2-dev.
    rev = "be9a862bddc4dca576d6df6c65907a646827e2ed";
    hash = "sha256-q7gi4586+5cM9y84pLxoc61/A/RbhI9pT3MBAWRzIjg=";
  };

  dashboardVersion = "2.103.1";
  # The dashboard also comes from our fork: branch v2.103.1-dev is v2.103.1
  # plus one change, the SSH dialog defaults to port 22022, where NetBird's SSH
  # server listens, instead of 22.
  dashboardSrc = fetchFromGitHub {
    owner = "penglei";
    repo = "dashboard";
    # Branch v2.103.1-dev.
    rev = "d58450292ec9164b513bb57da764d30a14f5c137";
    hash = "sha256-ziI2N2xUc+v4mIjJIn7lBFLC8ycdKlJlnL7Z2FGWO5k=";
  };
in
final: prev: {
  netbird = prev.netbird.overrideAttrs (old: {
    inherit version;
    inherit src;
    vendorHash = "sha256-HooQ/3G0dgKlLw8aBdF4hznLjBC8DxdVw/4HJH8WPIE=";
  });

  netbird-dashboard = prev.netbird-dashboard.overrideAttrs (old: {
    version = dashboardVersion;
    src = dashboardSrc;
    # Upstream dropped --legacy-peer-deps for 2.103.1; the hash below is for
    # the dependency tree npm resolves without it.
    npmFlags = [ ];
    env.NEXT_PUBLIC_DASHBOARD_VERSION = dashboardVersion;
    # The dependency cache is a fixed-output derivation built before
    # overrideAttrs runs, so it has to be pointed at the new source itself.
    npmDeps = old.npmDeps.overrideAttrs {
      src = dashboardSrc;
      outputHash = "sha256-Ug+WBL8kJPwovcx9yKwu3f1m6239Vp7wVHbzY3Gg1Fw=";
    };
  });
}
