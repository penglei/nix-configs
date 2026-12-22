final: prev:
let
  pkgs = final;
in
(import ./networking/netbird.nix { inherit (pkgs) lib fetchFromGitHub stdenv; }) final prev
// (with pkgs;
{
  # apple_sdk_extend.frameworks = let
  #   apple_sdk_maker = callPackage ./darwin/framework.nix {
  #     inherit buildPackages;
  #     inherit (darwin.apple_sdk) MacOSX-SDK;
  #   };
  # in { MediaRemote = apple_sdk_maker.privateFramework "MediaRemote" { }; };

  createscript = callPackage ./createscript.nix { };

  kubectl-kubectx = callPackage ./kubectl/kubectx.nix { };
  kubectl-kubecm = callPackage ./kubectl/kubecm.nix { };
  kubectl-nodeshell = callPackage ./kubectl/nodeshell.nix { };

  utm = (prev.utm.overrideAttrs (import ./darwin/utm.nix { inherit fetchurl makeWrapper; }).override);

  netnewswire = callPackage ./darwin/netnewswire.nix { };
  rectangle = callPackage ./darwin/rectangle.nix { };
  tart = callPackage ./darwin/tart.nix { };

  # droidsans_fonts = callPackage ./fonts/droidsans.nix { };
  # hack-nerd-font = callPackage ./fonts/hack.nix { }; Some symbols needed by neovim NvChad are missing.
  # apple-sfmono-font = callPackage ./fonts/sfmono.nix { };
  # apple-sfmono-nerd-font = callPackage ./fonts/sfmono-nerd.nix { };

  preview_open = callPackage ./darwin/preview.nix { };

  isabelle_app = callPackage ./darwin/isabelle.nix { };

  mynixcleaner = callPackage ./nix-cleaner.nix { };

  # nix-direnv = callPackage ./nix-direnv { };

  # koodo-reader = callPackage ./darwin/koodo-reader.nix { };

  # alacritty-custom = callPackage ./alacritty.nix {
  #   inherit (darwin.apple_sdk.frameworks)
  #     AppKit CoreGraphics CoreServices CoreText Foundation OpenGL;
  # };

  #bitwarden-desktop = callPackage ./darwin/bitwarden-desktop.nix { };
  #spacelauncher = callPackage ./darwin/spacelauncher.nix { };

  # sketchybar = callPackage ./darwin/sketchybar.nix { };

  presentation = callPackage ./darwin/presentation.nix { };
  adobe-reader = callPackage ./darwin/adobe-reader.nix { };
  keycastr = callPackage ./darwin/keycastr.nix { };
  keycodes = callPackage ./darwin/keycodes.nix { };
  hyperkey = callPackage ./darwin/hyperkey.nix { };

  alttab = callPackage ./darwin/alttab.nix { };
  snipaste = callPackage ./darwin/snipaste.nix { };

  yabai = prev.yabai.overrideAttrs (import ./darwin/yabai.nix { inherit fetchFromGitHub; }).override;

  shiori = callPackage ./shiori.nix { };
  passage = callPackage ./passage.nix { };

  nixos-installer = callPackage ./nixos-installer { };
  v2ray-plugin = callPackage ./networking/v2ray-plugin.nix { };
  sing-box-prebuilt = callPackage ./networking/sing-box.nix { };
  chinadns-ng = callPackage ./networking/chinadns-ng.nix { };
  sing-box-dashboard = callPackage ./networking/sing-box-dashboard.nix { };
  starlark-rust = callPackage ./starlark-rust.nix { };
  typst-prebuilt = callPackage ./darwin/typst.nix { };
  open-haskell-doc = callPackage ./darwin/scripts/open-haskell-doc.nix { };
  concealed-pbcopy = callPackage ./darwin/scripts/concealed-pbcopy.nix { };

  pbls-prebuilt = callPackage ./pbls.nix { };

  yazi-plugins = callPackage ./yazi { };

  ### linux
  zsh-vi-mode = callPackage ./zsh-vi-mode.nix { };
  prepare-session = callPackage ./linux/prepare-session.nix { };

  miniupnpc = callPackage ./miniupnpc.nix { };

})
