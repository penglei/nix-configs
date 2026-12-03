{ pkgs, config, ... }:
let
  lib = pkgs.lib;
  cfg = config.programs.zsh;
  zshcfg = {
    pluginsDir = if cfg.dotDir != null then cfg.dotDir + "/.zsh/plugins" else ".zsh/plugins";
    plugins = cfg.plugins;
  };
in
{
  home.packages = [ pkgs.nix-zsh-completions ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    autocd = true;
    defaultKeymap = "emacs";
    history = {
      size = 500000;
      save = 500000;
      path = "$HOME/.zsh_nix_history";
      #Statistic on the frequency of commands:
      #❯ export LC_ALL='C'; cat $HOME/.zsh_nix_history | awk '{print $1}' | sort | uniq -c | sort -s -n -k 1,1
    };
    plugins = [
      {
        name = "omz-completion";
        file = "lib/completion.zsh";
        src = pkgs.fetchFromGitHub {
          owner = "ohmyzsh";
          repo = "ohmyzsh";
          rev = "6df14641ac48b380c56e1c72aa86b57861fbfb70";
          sha256 = "sha256-bfaeszprKsaiPUhR8+QOtrLC57Dy3JOhXzntokkhLSI=";
        };
      }
      {
        name = "zsh-autopair";
        src = pkgs.fetchFromGitHub {
          owner = "hlissner";
          repo = "zsh-autopair";
          rev = "449a7c3d095bc8f3d78cf37b9549f8bb4c383f3d";
          sha256 = "sha256-3zvOgIi+q7+sTXrT+r/4v98qjeiEL4Wh64rxBYnwJvQ=";
        };
      }
    ];
    envExtra = "";

    #if NIX_PROFILES env is absent, completions wouldn't work.
    #initExtraBeforeCompInit = ''
    #  # HACK #67
    #  # Fix broken autocompletion. See https://github.com/nix-community/home-manager/issues/2562.
    #  fpath+=("${config.home.profileDirectory}"/share/zsh/site-functions "${config.home.profileDirectory}"/share/zsh/$ZSH_VERSION/functions "${config.home.profileDirectory}"/share/zsh/vendor-completions)
    #'';

    initContent =
      let
        #e.g. debug performance: zmodload zsh/zprof
        zshConfigEarlyInit = lib.mkOrder 500 ''
          if [[ -f $HOME/.zshlocal-first ]]; then
            source $HOME/.zshlocal-first
          fi
        '';
        # Alacritty has no shell integration, so modes enabled by a remote TUI
        # (mouse reporting, bracketed paste, kitty keyboard stack, alt screen,
        # DEC line-drawing charset) survive an ssh session killed by a network
        # drop. Reset them as soon as ssh returns.
        # https://github.com/alacritty/alacritty/issues/5949
        zshConfigSshModeReset = lib.mkOrder 900 ''
          _alacritty_reset_tty_modes() {
            # Multiplexers own their own mode state; emitting these into a pane
            # would desync them instead of fixing the outer terminal.
            [[ -z $TMUX && -z $STY ]] || return 0
            [[ -n $ALACRITTY_WINDOW_ID || $TERM == alacritty* ]] || return 0

            printf '\033[?2026l'                          # end synchronized output / flush
            printf '\017'                                 # SI: active charset back to G0
            printf '\033[?1049l'                          # leave alternate screen
            printf '\033[?1000l\033[?1002l\033[?1003l'   # mouse tracking
            printf '\033[?1005l\033[?1006l\033[?1007h'   # mouse encodings / alt scroll
            printf '\033[?1004l\033[?2004l'               # focus tracking / bracketed paste
            printf '\033[?25h\033[?1l\033[?6l\033[?7h'   # cursor / cursor keys / origin / wrap
            printf '\033[4l\033[0 q\033[m'                # insert mode / cursor style / SGR
            printf '\033>\033)B\033*B\033+B\033(B'        # numeric keypad / all charsets ASCII
            printf '\033[<4096u'                          # clear kitty keyboard mode stack
          }

          ssh() {
            command ssh "$@"
            local rc=$?
            _alacritty_reset_tty_modes
            return $rc
          }
        '';
        zshConfig = lib.mkOrder 1000 ''
          bindkey "^U" backward-kill-line
          bindkey -M menuselect '^[[Z' reverse-menu-complete

          setopt appendhistory
          setopt INC_APPEND_HISTORY

          #unset PATH introduced by plugins
          ${lib.concatStrings (
            map (plugin: ''
              # path[''${path[(I)${zshcfg.pluginsDir}/${plugin.name}]}]=()
            '') zshcfg.plugins
          )}

          if [[ -f $HOME/.zshlocal ]]; then
            source $HOME/.zshlocal
          fi
        '';
      in
      lib.mkMerge [
        zshConfigEarlyInit
        zshConfigSshModeReset
        zshConfig
      ];

  };
}
