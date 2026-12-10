{ fetchFromGitHub }:

# nixpkgs' yabai has no macOS 27 (Golden Gate) support. This fork is based on
# upstream v7.1.25 and adds scripting-addition offsets/patterns for 27.0.1 and
# 27.2 on both arm64e slices, plus fixes for space switching, Mission Control,
# black desktop and focus-follows-mouse stalls (asmvik/yabai#2842, #2802,
# #2823, #2851). The scripting addition is rebuilt too, so after switching
# forks: rebuild, restart the service, and `sudo yabai --load-sa`.
{
  override = _finalAttrs: _previousAttrs: {
    version = "7.1.25-macos27-psygo-2026-12-01";
    src = fetchFromGitHub {
      owner = "psygo";
      repo = "yabai";
      rev = "0408da20c2b227a924eecd94d4d304c4b1e629d1";
      hash = "sha256-WpbxqBW/A9lhbZR6i2d/TncGiAKRyW9G1QQvWOzDnyM=";
    };
    doInstallCheck = false;
  };
}
