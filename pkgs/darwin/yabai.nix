{ fetchFromGitHub }:

# Local aggregation of macOS 27 (Golden Gate) fixes on top of upstream master
# b96339d (already includes #2856, #2851, #2823, #2816):
#   - 5e1472b (psygo/yabai)          #2842 scripting addition for 27.0.1/27.2,
#                                     OSAX_VERSION 2.1.35
#   - 81b46ef (bottlebrushes/yabai)  #2857 register 815/816 so orderOut/orderFront
#                                     re-tiles immediately instead of leaving a gap
#   - d2e19b8 (local)                #2857 hand off focus when the focused window
#                                     is ordered out on close (Cmd+W)
#   - d6c768c (local)                #2857 drop ghost bsp nodes whose window
#                                     object is already gone
#   - 52f3909 (local)                #2857 check node liveness before space window
#                                     list membership; macOS 27 keeps reporting
#                                     orderOut'd ids, hiding stale nodes
#   - b0cd978 (local)                #2857 refresh the AX reference on orderIn;
#                                     the stale ref silently drops frame updates
#   - 95bd6ae (local)                #2857 restore the previous bsp slot on
#                                     orderIn instead of the leftmost leaf
# The scripting addition changes, so after switching forks: rebuild, restart the
# service, and `sudo yabai --load-sa`.
{
  override = _finalAttrs: _previousAttrs: {
    version = "7.1.25-macos27-merged-2026-12-10";
    src = fetchFromGitHub {
      owner = "penglei";
      repo = "yabai";
      rev = "95bd6ae061e9327647c57103c8897fea1385dff2";
      hash = "sha256-TClIFdIbHKWfE7TRCN5ZP7ivIN3lZuY6AXu8lO4NTYU=";
    };
    doInstallCheck = false;
  };
}
