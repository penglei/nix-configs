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
    # 23491: sing-box's inbound for clients from outside; keep in step with
    # `shadowtls` in services/sing-box/addr.ncl.
    allowedTCPPorts = [ 80 443 22 23491 ]; # extras
    extraInputRules = ''
      iifname != ${config.netaddr.iface.wan.name} accept
    '';
    filterForward = false;
    checkReversePath = false;
  };
}

