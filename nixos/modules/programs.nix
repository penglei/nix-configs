{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    git
    git-lfs # the repository tracks stuff/pre-builtis with lfs
    ripgrep
    pstree
    file
    curl
    gnumake
    bridge-utils
    nixVersions.latest
    conntrack-tools
    dnsutils # contains dig, nslookup
    neovim
    lsof
    tree
    nixos-rebuild-ng
    iotop
    iftop
  ]; # merge syntatics
}
