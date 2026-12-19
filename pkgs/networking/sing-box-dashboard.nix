{
  lib,
  stdenvNoCC,
  nodejs,
  pnpm,
  fetchPnpmDeps,
  pnpmConfigHook,
  buf,
  fetchgit,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "sing-box-dashboard";
  version = "0.1.0-unstable-2026-12-16";

  src = fetchgit {
    url = "https://github.com/SagerNet/sing-box-dashboard.git";
    rev = "8dc3deb770cb39bdb53724bff84b687c68b7d4a7";
    # the submodule is fetched separately (see colorSchemes)
    fetchSubmodules = false;
    hash = "sha256-2ZS8QfioErQWyzqVlMCSRaCiKSuS8THPKgRi6r3g2b8=";
  };

  # scripts/gen-terminal-themes.mjs reads the `windowsterminal` directory of
  # the vendor/iterm2-color-schemes submodule; the rest of that repository is
  # screenshots.
  colorSchemes = fetchgit {
    url = "https://github.com/mbadolato/iTerm2-Color-Schemes.git";
    rev = "27cbbb5ee7e98ff15484e7342b07a20606260176";
    sparseCheckout = [ "windowsterminal" ];
    hash = "sha256-Kk5XM00LTBFvvf8U54vrNiEPas+8kbnzRsGoO9JlGCQ=";
  };

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname src;
    fetcherVersion = 5;
    hash = "sha256-EyDvEKjeXA31r28TmdCI0tiCEDTSCi2FG7l2igitecY=";
  };

  # pnpmConfigHook is added to nativeBuildInputs: it installs the offline
  # dependencies from pnpmDeps before the build.

  nativeBuildInputs = [
    nodejs
    pnpm
    pnpmConfigHook
    buf
  ];

  buildPhase = ''
    runHook preBuild

    pnpm exec buf generate
    node scripts/gen-terminal-themes.mjs "$colorSchemes/windowsterminal"
    pnpm build

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    cp -r dist "$out"

    runHook postInstall
  '';

  meta = {
    description = "Web dashboard for sing-box, served by its `api` service";
    platforms = lib.platforms.all;
  };
})
