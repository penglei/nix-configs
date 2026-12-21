{
  config,
  pkgs,
  hostname,
  options,
  ...
}:
{
  imports = [
    ./network/interface.nix
    ./network/netaddr.nix
    ./network/firewall.nix
    ./network/nat.nix
    ./services/dhcpcd-pd.nix # 从wan申请pd并配置给br-lan

    ./services/nft-rules.nix

    #{
    ./services/kea.nix # dhcpv4
    ./services/radvd.nix # ra服务，通过br-lan在局域网内广播ra消息

    #dns: dnsmasq serves the LAN and resolves .lan names; its upstream is
    #sing-box's DNS module, which splits the domains between the ISP's servers
    #and a resolver reached through the proxy.
    ./services/dnsmasq.nix # dnsmasq可以同时提供: dhcpv4, ra, dns

    #}

    ./services/pppoe.nix
    ./services/pppoe-hooks.nix

    ./services/sing-box.nix
    ./services/p2p.nix
    ./services/ddns.nix
    ./services/nginx.nix # the TLS entry point the services publish their paths on
    ./services/netbird.nix
  ];

  boot.loader.timeout = 1;
  boot.kernelModules = [ "wireguard" ];
  environment.systemPackages = with pkgs; [
    wireguard-tools
    tcpdump
    iftop
    iotop
    bottom
    htop
    jq
  ];

  #disable network scripting configuration
  #https://wiki.nixos.org/wiki/Systemd/networkd
  #https://www.reddit.com/r/NixOS/comments/1fwh4f0/networkinginterfaces_vs_systemdnetworknetworks/
  networking = {
    hostName = hostname;

    useNetworkd = true;
    useDHCP = false;
    nftables.enable = true;

    timeServers = options.networking.timeServers.default ++ [ "ntp.aliyun.com" ];

    #diasble for router employed pppoe
    #useDHCP = true; #disable for router
    #dhcpcd.enable = true;

    #has enabled by services.resolved
    #resolvconf.enable = true;

    # configure nameservers manually
    nameservers = [ config.netaddr.ipv4.dns ];
    search = [ "lan" ];
  };

  #this also enable 'services.resolved', see also 'nixpkgs/nixos/modules/system/boot/networkd.nix'.
  systemd.network.enable = true;
  services.resolved = {

    #disable llmnr
    llmnr = "false";
    # domain = ".";
  };

  #disable mdns. These two keys have no module option in current nixpkgs, which
  #only exposes the [Resolve] keys under `services.resolved.settings`, so use a drop-in.
  environment.etc."systemd/resolved.conf.d/90-no-mdns.conf".text = ''
    [Resolve]
    MulticastDNS=no
    ReadEtcHosts=no
  '';

  # services.ntp.enable = true;
  services.timesyncd.enable = true;

  systemd.services."systemd-networkd" = {
    environment.SYSTEMD_LOG_LEVEL = "debug";
  };
}
