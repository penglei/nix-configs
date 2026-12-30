{ config, lib, ... }:

let
  inherit ((import ../../config.nix).ssh) publicKeys;
  keys = [ publicKeys.yubikey ] ++ lib.optional (config.home.username == "penglei") publicKeys.short-term;
in {
  # Every activation replaces authorized_keys; grant access here, not by hand.
  home.activation.SetupAuthorizedSSHKeys =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ ! -v DRY_RUN ]]; then
        mkdir -p "$HOME/.ssh"
        printf '%s\n' ${lib.escapeShellArgs keys} > "$HOME/.ssh/authorized_keys"
      fi
    '';

  home.file.".ssh/config".text = ''
    Host *
      ServerAliveInterval 120
      TCPKeepAlive no
      ForwardAgent yes
      StrictHostKeyChecking no

    Include config.d/*

  '';
}
