{
  hostname,
  lib,
  pkgs,
  config,
  ...
}:
{

  imports = [
    # ./modules/keeping.nix
    # ./modules/tat-agent.nix
    ./modules/netbird-client.nix

    ./modules/sing-box-gateway.nix
  ];
  fileSystems."/data" = {
    device = "/dev/disk/by-label/data";
    fsType = "btrfs";
  };

  boot.loader.timeout = 1;
  boot.kernelModules = [ "wireguard" ];

  netbird-client = {
    enable = true;
    managementUrl = "https://vnet.ybyte.org:6443";
    hostname = "cloud-dev";
    # This machine serves its own SSH on 22, so NetBird SSH answers elsewhere.
    sshServerPort = 22022;
  };
  services.netbird.useRoutingFeatures = "client";

  sops.secrets = lib.genAttrs [ "gateway/profile" "gateway/proxies" ] (_: {
    sopsFile = ../secrets/cloud-dev.yaml;
    mode = "0400";
    restartUnits = [ "sing-box-gateway.service" ];
  });
  sing-box-gateway = {
    enable = true;
    profile = config.sops.secrets."gateway/profile".path;
    proxies = config.sops.secrets."gateway/proxies".path;
    ruleSetDir = pkgs.callPackage ./router/services/sing-box-rule-sets.nix { };
  };
  systemd.services.sing-box-gateway = {
    after = [ "netbird.service" ];
    wants = [ "netbird.service" ];
  };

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
