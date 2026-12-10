{ fetchFromGitHub }:

# Local aggregation of macOS 27 (Golden Gate) fixes on top of upstream master
# b96339d (already includes #2856, #2851, #2823, #2816). Cherry-picked:
#   - 5e1472b (psygo/yabai)          #2842 scripting addition for 27.0.1/27.2,
#                                     OSAX_VERSION 2.1.35
#   - 81b46ef (bottlebrushes/yabai)  #2857 register 815/816 so orderOut/orderFront
#                                     re-tiles immediately instead of leaving a gap
# The scripting addition changes, so after switching forks: rebuild, restart the
# service, and `sudo yabai --load-sa`.
{
  override = _finalAttrs: _previousAttrs: {
    version = "7.1.25-macos27-merged-2026-12-10";
    src = fetchFromGitHub {
      owner = "penglei";
      repo = "yabai";
      rev = "57bddccef879e98c0d1c8fff06436b7de436ea7b";
      hash = "sha256-/jNU95V4yKueQ2sKd+SSLs9ALclyuE+IDHSoFLAV0VM=";
    };
    doInstallCheck = false;
  };
}
