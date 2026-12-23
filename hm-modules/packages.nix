{ pkgs, ... }:

{
  home.packages =
    with pkgs;
    [
      fortune
      coreutils-full
      getopt
      gnused
      gnugrep
      gnutar
      pstree
      tree
      watch
      findutils
      help2man
      ascii
      libiconv
      gnumake
      cmake
      ninja
      openssh
      openssl # openssl and openssh should be paired, don't use macOS default
      htop
      bottom
      rsync
      wget
      miniupnpc
      curl
      xz
      zstd
      rhash
      ripgrep
      ast-grep
      fd
      jq
      yq-go
      fx
      bat
      git-lfs
      tig
      tmux
      fzf
      asciinema # terminal recording
      socat
      sops
      age
      diceware
      pwgen
      ssh-tools
      hyperfine # performance test
      #ghostscript
      hexyl

      fastfetch
      #rar
      #! rar is an unfree software, but we can't set allowunfree at this moment(2022-11-08)
      #! if we enable it, tedious commond `NIXPKGS_ALLOW_UNFREE=1 home-manager switch --impure`
      #! must be executed to switch home configuration.

      # wireguard-tools

      difftastic

      helix # modern editor

      watchexec

      mynixcleaner

      ##editor (lsp) — needed on both Linux and Darwin.
      # Keep the language servers out of the Darwin-only list below: cloud-dev
      # is x86_64-linux, so anything there never reaches its PATH and nvim
      # fails to spawn jsonls/bashls/html/nil_ls (notifications + lsp.log noise).
      nil # nil-language-server
      yaml-language-server
      bash-language-server
      typescript-language-server
      vscode-langservers-extracted # HTML/CSS/JSON/ESLint language servers extracted from vscode

    ]
    ++ lib.optionals stdenvNoCC.hostPlatform.isDarwin [
      bashInteractive
      git-cliff
      lazygit
      git-filter-repo
      gnupg # full with gui
      chezmoi
      concealed-pbcopy
      passage
      cfssl
      yubikey-manager
      yubico-piv-tool
      age-plugin-yubikey
      yabai
      skhd
      hyperkey
      keycodes
      keycastr
      sketchybar
      kitty
      utm
      graphviz
      # presentation

      #mpv
      # unar # yazi lsar plugin requires it

      tart # vm hypervisor
      yazi # terminal file explorer

      chafa # converts image data suitable for display in a terminal

      netnewswire
      # isabelle_app

      preview_open # script wrapper for Preview.app
      #koodo-reader
      #skimpdf
      # sioyek  # Qt implemented
      #adobe-reader

      #bitwarden-desktop
      #rar #NIXPKGS_ALLOW_UNFREE=1 nix profile install nixpkgs#rar --impure
      p7zip
      libarchive # for decompress .pkg installer
      #duti # set default applications in alfred
      #chez-racket
      alttab
      snipaste
      shiori # web bookmarks
      netbird # client; the daemon is installed as described in darwin/netbird.nix

      trash-cli

      # go_1_22
      #gotools #these plugins are managed by neovim ray-x/go.vim plugin.
      nodejs

      typos # source code typo checking

      kubectl
      k9s
      #kustomize
      #krew
      kubectl-kubectx
      kubectl-kubecm
      kubectl-nodeshell

      sqlite.out # for neovim telescope plugin

      ##editor (dap, linter, formatter) — darwin-only

      nixfmt
      prettier
      prettierd
      yamlfmt
      shfmt

      #pbls requirements
      pbls-prebuilt
      protobuf
      buf # buf contains format tool

      #lisp
      parinfer-rust # vim plugin for lisp brackets

      #python
      python3 # or customize (python3.withPackages (ps: [ ps.numpy ps.pygments]))
      python3Packages.uv # package manager
      python3Packages.python-lsp-server
      isort
      black

      lua
      #lua5_1
      luarocks
      stylua
      lua-language-server

      ffmpeg
      wabt

      #starlark
      # starlark-rust
      buildifier

      typst
      typstyle
      tinymist

      #for neovim Snacks image
      imagemagick
      ghostscript
      mermaid-cli
      pngpaste
      tectonic

      ## java env
      #gradle
      #openjdk
      #jdt-language-server

      #others
      koka
      llama-cpp

      librsvg
      tree-sitter
      postgresql
      imagemagick

      mitmproxy
      mycli
      mysql84
      pv
      toxiproxy
    ]
    ++ lib.optionals stdenvNoCC.hostPlatform.isLinux [
      m4
      libtool
      autoconf
      automake

      #binutils #`ld` is not recommended installing globally.

      #(gnupg.override {
      #  enableMinimal = true;
      #  guiSupport = false;
      #})
      (gnupg.overrideAttrs (
        finalAttrs: previousAttrs: {
          postInstall = ''
            # add gpg2 symlink to make sure git does not break when signing commits
            ln -s $out/bin/gpg $out/bin/gpg2

            # Make libexec tools available in PATH
            for f in $out/libexec/; do
              if [[ "$(basename $f)" == "gpg-wks-client" ]]; then continue; fi
              ln -s $f $out/bin/$(basename $f)
            done
          '';
        }
      ))
    ];
}
