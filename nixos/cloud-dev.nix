{
  hostname,
  lib,
  pkgs,
  config,
  ...
}:
{

  imports = [
    ./modules/keeping.nix
    ./modules/tat-agent.nix
    ./modules/netbird-client.nix
  ];
  fileSystems."/data" = {
    device = "/dev/disk/by-label/data";
    fsType = "btrfs";
  };

  boot.loader.timeout = 1;
  boot.kernelModules = [ "wireguard" ];

  # A peer of the home NetBird network. Its control plane runs on the router,
  # behind a certificate every client trusts on its own.
  netbird-client = {
    enable = true;
    managementUrl = "https://pltt.ybyte.org:21529";
    hostname = "cloud-dev";
    # From sops, decrypted at boot from this host's own secrets file.
    setupKeyFile = config.sops.secrets."netbird/setup-key".path;
  };
  # This host's key (derived from its ssh host key) opens cloud-dev.yaml and
  # nothing else, so it never gets the repository's other secrets. They are
  # decrypted when the system is activated, before any service starts.
  sops = {
    defaultSopsFile = ../secrets/cloud-dev.yaml;
    secrets."netbird/setup-key" = { };
  };
  # To select the home network's routes (the LAN behind the router).
  services.netbird.useRoutingFeatures = "client";

  networking = {
    hostName = hostname;
    useDHCP = lib.mkDefault true;
    useNetworkd = true;
    nftables.enable = true;
  };

  services.openssh = {
    ports = [
      22
      36000
    ];
  };

  #this also enable 'services.resolved'
  systemd.network.enable = true;
  systemd.services."systemd-networkd" = {
    environment.SYSTEMD_LOG_LEVEL = "debug";
  };

  #This is important for vscode server
  programs.nix-ld.enable = true;

  # Without swap a runaway process (e.g. codelldb) makes the kernel thrash on
  # file-backed pages instead of OOM-killing: the box hangs with OOMKills=0.
  # zram gives oomd a swap signal; pressure rules kill the offending cgroup early.
  zramSwap = {
    enable = true;
    memoryPercent = 25;
  };
  systemd.oomd = {
    enableRootSlice = true;
    enableSystemSlice = true;
    enableUserSlices = true;
  };
  # Kill the largest swap consumer before zram fills up (Fedora default).
  systemd.slices."-".sliceConfig.ManagedOOMSwap = "kill";

  services.timesyncd.enable = true;

  environment.systemPackages = with pkgs; [
    wireguard-tools
    tcpdump
    python3
    buildah
    skopeo
    podman
    iotop
    iftop
    jq

    unzip
  ];
  system.stateVersion = "23.05";
}
