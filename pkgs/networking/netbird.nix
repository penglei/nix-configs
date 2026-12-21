# nixpkgs pins NetBird to 0.82.0. Every component (client, management, signal,
# relay, proxy, combined) is built from the same derivation, `netbird`, so
# replacing its source and module hash upgrades all of them together.
#
# netbird-ui and netbird-dashboard are not covered: the UI needs a matching
# pnpm dependency hash and the dashboard is a separate release.
{ lib, fetchFromGitHub }:

let
  version = "0.85.2";
  src = fetchFromGitHub {
    owner = "netbirdio";
    repo = "netbird";
    tag = "v${version}";
    hash = "sha256-XNaP3e31k7KJhheHUU0s37l9INj3FRqK+N19H1hEYL8=";
  };
in
final: prev: {
  netbird = prev.netbird.overrideAttrs (old: {
    inherit version src;
    vendorHash = "sha256-HooQ/3G0dgKlLw8aBdF4hznLjBC8DxdVw/4HJH8WPIE=";
  });
}
