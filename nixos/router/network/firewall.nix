{ config, ... }: {

  # networking.firewall.extraCommands = with pkgs.lib; ''
  #   ${pkgs.nftables}/bin/nft -f - <<EOF
  #   table inet ab-forward;
  #   flush table inet ab-forward;
  #   table inet ab-forward {
  #     chain FORWARD {
  #       type filter hook forward priority filter; policy drop;
  #       ct state related,established accept;
  #       ${optionalString null ""}
  #     }
  #   }
  #   EOF
  # '';

  networking.firewall = {
    enable = true;
    logRefusedConnections = false;
    logRefusedPackets = false;
    # sing-box's inbound for clients from outside. Port 80 is for the LAN
    # only (the services' pages): the ISP blocks it today, but it stays
    # closed here whatever changes at the ISP.
    allowedTCPPorts = [
      443
      22
      (import ../services/sing-box/ports.nix).shadowtls
    ]; # extras
    extraInputRules = ''
      iifname != ${config.netaddr.iface.wan.name} accept
    '';
    filterForward = false;
    checkReversePath = false;
  };
}

