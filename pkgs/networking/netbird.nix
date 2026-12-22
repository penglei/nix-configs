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
  src = fetchFromGitHub {
    owner = "netbirdio";
    repo = "netbird";
    tag = "v${version}";
    hash = "sha256-XNaP3e31k7KJhheHUU0s37l9INj3FRqK+N19H1hEYL8=";
  };

  # On macOS the client comes from our fork, which fix a bug:
  # a reconnect to the management, signal or relay service follows the routing
  # table unless its destination is routed into NetBird's own interface, the
  # same way the first connection does. Without it the client never reconnects
  # on a network that reaches the control plane only through another VPN.
  darwinSrc = fetchFromGitHub {
    owner = "penglei";
    repo = "netbird";
    # Branch macos-control-plane-dialer.
    rev = "afa2c720afb8d8a748a4c9f24fe50ef997c9efe1";
    hash = "sha256-4nMkzkGNbyTanYCXVtcJsgmdCXk4eK53JDiv26cZx7M=";
  };

  dashboardVersion = "2.103.1";
  dashboardSrc = fetchFromGitHub {
    owner = "netbirdio";
    repo = "dashboard";
    rev = "v${dashboardVersion}";
    hash = "sha256-kPblLs7W7jxwZ/dt+gQQr7jqW6zlaYjOpmdMmrKqFow=";
  };
in
final: prev: {
  netbird = prev.netbird.overrideAttrs (old: {
    inherit version;
    src = if stdenv.hostPlatform.isDarwin then darwinSrc else src;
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
