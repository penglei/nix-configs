# My all-in-one, deterministic Nix configurations

My Nix configuration, kept in a single flake. It does three things for me:

1. **Package manager for my Mac.** Home Manager on macOS, without nix-darwin. The tools I use every day, such as the shell, editors, Git, the window manager and the input method, are all declared here.
2. **My home router.** A NixOS machine that handles PPPoE, DHCP, DNS, firewall/NAT and transparent proxying for the whole LAN.
3. **Dev machines and VMs.** NixOS configurations for development machines and virtual machines.

The same shell, Git and editor settings follow me across all of them.

## Machines

| Flake attribute | System | What it is |
| --- | --- | --- |
| `penglei.aarch64-darwin` | macOS | My daily machine, managed by Home Manager only. |
| `router` | NixOS `x86_64-linux` | Home router: PPPoE with IPv6 prefix delegation, DHCPv4/RA, dnsmasq, nftables firewall and NAT, transparent proxy and split DNS with sing-box, DDNS. |
| `cloud-dev`, `vmm-dev` | NixOS `x86_64-linux` | Remote development machines. `vmm-dev` is the same machine installed with disko. |

## How it is put together

- **One flake, three ways to apply it**

  | Machine | What runs |
  | --- | --- |
  | macOS | Home Manager standalone (`homeConfigurations`) |
  | NixOS | `nixos-rebuild` with Home Manager as a NixOS module (`nixosConfigurations`) |
  | Other Linux | Home Manager standalone (`ubuntu.*`) |

- **Shared profiles.** `profiles.nix` composes Home Manager modules into the profiles `slim`, `base`, `linux`, `darwin` and `router`. Each machine picks one in `machines.nix`. Every machine gets the same zsh, Git and editor setup; only the extras differ.
- **Custom packages as an overlay.** `pkgs/` holds packages that are missing from nixpkgs or that I override, exposed as `overlays.default` and used by every configuration.
- **Secrets with sops-nix.** Encrypted files live in `secrets/`; keys are managed with `make update-sops`.
- **Cross-compilation shells.** `nix develop .#<triple>` gives a shell that cross-builds for Linux from the Mac, with `<triple>-static` variants for musl.

## Layout

```
flake.nix          flake inputs and outputs
machines.nix       NixOS hosts
profiles.nix       shared Home Manager profiles
hm-modules/        Home Manager modules
nixos/             NixOS modules, one directory per machine
pkgs/              custom packages and overrides
nvim/              Neovim configuration
secrets/           sops-nix configuration
chezmoi_dot_root/  dotfiles applied by chezmoi
scripts/           maintenance and deployment scripts
```

## Daily use

```console
$ direnv allow      # or run "nix develop", which provides home-manager, ssh-to-age and ssh-to-pgp
$ make apply        # apply the configuration to the current machine
$ make build        # build only, do not activate
```

`make apply` does the right thing for the host it runs on: on macOS it runs `chezmoi apply` and then `home-manager switch`; on NixOS it runs `sudo nixos-rebuild switch`; on another Linux distribution it runs Home Manager with the current user.

| Target | Purpose |
| --- | --- |
| `make update-router` | Build the router system, copy it to the router and switch. |
| `make rsync SERVER=<host>` | Sync this repository to `/data/nix-configs` on a Linux build machine. |
| `make update-sops` | Re-encrypt secrets after the key list in `.sops.yaml` changes. |
| `make edit-backup`, `make restore` | Edit and restore the encrypted backup of keys and passphrases. |
| `make pin-registry` | Pin the global flake registry (`nixpkgs`, `home-manager`) to the revisions in `flake.lock`. |
| `make upgrade-nix` | Upgrade Nix itself on macOS (multi-user install). |

## Rebuilding a machine from scratch

This repository is written for my own machines and is not meant to be reused as it is. This section records the steps I follow when a machine has to be set up again from a fresh installation. The repository has to be cloned into my home directory, because Neovim and chezmoi expect to find it there.

### macOS

1. Add the following to `/etc/nix/nix.conf`:

   ```ini
   build-users-group = nixbld
   experimental-features = nix-command flakes
   trusted-users = root penglei
   ```

2. Bootstrap Home Manager:

   ```console
   $ nix --extra-experimental-features nix-command --extra-experimental-features flakes run nixpkgs#home-manager switch -- --flake .#penglei.aarch64-darwin
   ```

3. Restore keys and passphrases with `make restore`. After placing the private key in `~/.gnupg/private-keys-v1.d`, restart the agent:

   ```console
   $ gpgconf --kill gpg-agent
   $ gpgconf --launch gpg-agent
   ```

<details>
<summary>Manual steps that Nix cannot do for me</summary>

**sudo.** Add to `/etc/sudoers.d/user`:

```sudoers
penglei ALL=(root) NOPASSWD: /usr/bin/su -
```

The `pam_smartcard` module is enabled by default; nothing to configure.

**Window management (yabai, skhd, sketchybar).**

1. Disable most default keyboard shortcuts in *Launchpad & Dock*, *Mission Control*, *Keyboard*, *Services* and *Spotlight*. In **Mission Control** keep:
   - `Option + Up`: Mission Control
   - `Option + Down`: Application Windows
2. *Modifier Keys*: Caps Lock -> Control.
3. Disable "Automatically rearrange Spaces based on most recent use" in `Desktop & Dock > Mission Control`.

</details>

### NixOS

```console
$ sudo nixos-rebuild switch --flake .#<host>
```

## Notes to self

Things I keep forgetting.

### Nix

- A flake only sees files tracked by Git. Run `git add` on new files, or they are silently left out of the build.
- Roll back a NixOS machine to the previous generation:

  ```console
  # /nix/var/nix/profiles/system-<n>-link/bin/switch-to-configuration switch
  ```

- A fresh NixOS has no vim, only nano. Get one temporarily:

  ```console
  $ nix --extra-experimental-features nix-command --extra-experimental-features flakes shell nixpkgs#vim
  ```

- Trim journald:

  ```console
  # journalctl --rotate
  # journalctl --vacuum-time=1h
  ```

- Check Home Manager release notes after an update: `home-manager news --flake .`.

### Deploying the router

- The Mac cannot build the router system. Build on a Linux machine (`make rsync SERVER=<host>`, then `nixos-rebuild build --flake .#router`) or on the router itself, then `nix copy` and switch.
- Arm a rollback timer before switching. Pass the program and its argument as separate words, otherwise `systemd-run` cannot find the executable and the safety net is silently missing:

  ```console
  # systemd-run --on-active=15m --unit=router-rollback /run/current-system/bin/switch-to-configuration switch
  # systemctl stop router-rollback.timer   # once the new system is verified
  ```

- A switch may exit with status 4 and take a few minutes because reloading `dbus-broker` in user sessions times out. Judge the result with `systemctl --failed`, not by the exit code.
- A large switch restarts `pppd`; expect the WAN to drop for a few minutes.
- Boot entries are not updated during a switch, so a new kernel only takes effect after a reboot.
- If the switch touched sing-box, run `systemctl restart sing-box` afterwards: the switch restarts it with the old unit's startup script, which still renders the old configuration.
- Never edit `/var/lib/sing-box/config.json` by hand. It is generated from this repository on every start.

### macOS

<details>
<summary>zsh: replace the Nix installer's environment injection</summary>

In a flake directory, direnv's `use flake` sets up the shell, but a later `nix shell <pkg>` has no effect in that shell. The cause is PATH priority: subshells that re-read `zshrc` are not reentrant. Replacing the installer's `nix-daemon.sh` block with the following fixes it:

```zsh
XDG_DATA_DIRS=${XDG_DATA_DIRS:-/usr/local/share:/usr/share}
export NIX_PROFILES="/nix/var/nix/profiles/default $HOME/.nix-profile"

setopt local_options shwordsplit
export NIX_SSL_CERT_FILE=/etc/ssl/cert.pem
for i in $NIX_PROFILES; do
  if [ ! -e "$NIX_SSL_CERT_FILE" ]; then
    if [ -e "$i/etc/ssl/certs/ca-bundle.crt" ]; then
      export NIX_SSL_CERT_FILE=$i/etc/ssl/certs/ca-bundle.crt
    fi
  fi

  if [ -e "$i/bin" ]; then
    if ! [[ :$PATH: == *:"$i/bin":* ]]; then
      export PATH="$i/bin:$PATH"
    fi
  fi
  if [ -e "$i/share" ]; then
    if ! [[ :$XDG_DATA_DIRS == *:"$i/share"* ]]; then
      export XDG_DATA_DIRS="$XDG_DATA_DIRS:$i/share"
    fi
  fi
done
unset i
```

If TLS breaks (for example after `nix profile remove cacert`), point `NIX_SSL_CERT_FILE` at `/etc/ssl/cert.pem` again.

</details>

<details>
<summary>Rime / Squirrel: redeploy after a configuration change</summary>

1. Run `home-manager switch` to re-link the Rime configuration.
2. Remove the build cache: `rm -rf ~/Library/Rime/build`.
3. Click *Deploy* in the Squirrel menu.

Logs are in `$TMPDIR/rime.squirrel/`. `installation.yaml` must be writable after upgrading Squirrel.

</details>

## References

<details>
<summary>Reference links</summary>

- **Shell expansion**
  - [Bash Parameter Expansion](https://www.gnu.org/software/bash/manual/html_node/Shell-Parameter-Expansion.html)
  - [Zsh Expansion](https://zsh.sourceforge.io/Doc/Release/Expansion.html)
  - [Zsh Modifiers](https://zsh.sourceforge.io/Doc/Release/Expansion.html#Modifiers)
  - [Zsh Parameter Expansion](https://zsh.sourceforge.io/Doc/Release/Expansion.html#Parameter-Expansion)
  - [Remove entry from array](https://stackoverflow.com/questions/3435355/remove-entry-from-array)
  - [Check if zsh array contains value](https://unix.stackexchange.com/questions/411304/how-do-i-check-whether-a-zsh-array-contains-a-given-value)
- **macOS**
  - [NSUserDefaults](https://juejin.cn/post/6844903464300969991)
  - [Awesome macOS apps](https://github.com/icopy-site/awesome-cn/blob/master/docs/awesome/open-source-mac-os-apps.md)
- **Rime input method**
  - [rime-ice](https://github.com/iDvel/rime-ice)
  - [Grammar model](https://github.com/lotem/rime-octagram-data/tree/hans)
  - [*Shift+Space* as switcher key](https://github.com/rime/squirrel/issues/113)
- **Fonts**
  - [LaTeX "Kaiti SC" cannot be found](https://jia.je/software/2021/02/09/big-sur-m1-latex-kaiti-fonts/)
  - [Linux fontconfig matching mechanism](https://catcat.cc/post/2020-10-31/)
  - [Nerd icon font cheat sheet](https://www.nerdfonts.com/cheat-sheet)

</details>
