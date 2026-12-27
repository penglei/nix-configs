{
  pkgs,
  lib,
  config,
  ...
}:
let

  configFile = "sing-box-client/config.json";
  configFilePath = config.sops.templates."${configFile}".path;
  #`pkg.writeText` will store sensitive data in `/nix/store`, which is accessible to everyone.
  #configFilePath = pkgs.writeText "config.json" (builtins.toJSON cfg);
  sops_replace_py = ''
    import re, hashlib, sys
    print(
      re.sub(
        r"<PLACEHOLDER:([^>]+)>|\"<RAW-PLACEHOLDER:([^>]+)>\"",
        lambda m:
          "<SOPS:"+hashlib.sha256((m.group(1) or m.group(2)).encode()).hexdigest()+":PLACEHOLDER>",
        open(sys.argv[1]).read()), end="")
  '';
  templates =
    pkgs.runCommand "sing-box-config-template"
      {
        src = ./sing-box;
        buildInputs = [
          pkgs.bash
          pkgs.coreutils-full

          #nickel renders configuration in first stage:
          # render to json that contains custom key placeholder: <PLACEHOLDER:keypath>
          pkgs.nickel

          #python renders configuration in second stage:
          # replace custom key placeholer to sops key placeholder: <PLACEHOLDER:key's sha256>
          pkgs.python3Minimal

          #wrap the data files as rule-set sources, then compile them to .srs
          pkgs.jq
          pkgs.sing-box-prebuilt
        ];
      }
      ''
        export GATEWAY_ADDR=${config.netaddr.ipv4.gateway}
        export PORTS_JSON='${builtins.toJSON (import ./sing-box/ports.nix)}'
        export DASHBOARD_PATH=${pkgs.sing-box-dashboard}
        export CHINA_DNS_SERVER="<CHINA-DNS-SERVER>"
        export SING_BOX=${lib.getExe pkgs.sing-box-prebuilt}
        # the domain lists and chnroute that become the rule-sets
        export DATA_DIR=${./data}

        # Run by bash command instead of run build.sh directly,
        # because the build environment(chroot) doesn't provide the /usr/bin/env
        bash $src/hack/build.sh $out

        python3 -c '${sops_replace_py}' $out/config.json > config.json
        mv config.json $out/
        cp $out/config.json $out/template.txt
      '';
  PPPoEDNSServersFile = "/var/lib/pppoe/dns-servers";
  proxiesSecret = config.sops.secrets."sing-box/proxies".path;
  tproxy = import ./sing-box/tproxy.nix;
  ports = import ./sing-box/ports.nix;
in
{

  sops-keys = [
    "main-password"
    "sing-box/hk-alpha/address"
    "sing-box/hk-alpha/shadowtls/server_name"

    # one JSON document: the fields of the line-* outbounds and, by
    # subscription, the proxies the service turns into outbounds
    "sing-box/proxies"
  ];

  sops.templates."${configFile}" = {
    # content = builtins.readFile ./templates/config.json;
    content = builtins.readFile "${templates}/config.json";
    mode = "0400";
  };

  environment.systemPackages = [ pkgs.sing-box-prebuilt ];

  # The dashboard on the LAN's plain HTTP port, as http://<router>/sing-box/.
  # sing-box serves the page under /dashboard/; the page links its files
  # relatively, so it works from under a path of its own. The page's API calls
  # go to the origin's root whatever path the page is at, so that path is sent
  # on from the root as well.
  services.nginx.virtualHosts."_" = {
    locations."= /sing-box".extraConfig = "return 301 /sing-box/;";
    locations."/daemon.StartedService/" = {
      proxyPass = "http://${config.netaddr.ipv4.gateway}:${toString ports.dashboard}/daemon.StartedService/";
      # The API streams its answers.
      extraConfig = "proxy_buffering off;";
    };
    locations."/sing-box/" = {
      proxyPass = "http://${config.netaddr.ipv4.gateway}:${toString ports.dashboard}/dashboard/";
    };
  };

  systemd.packages = [
    pkgs.sing-box-prebuilt
    templates
  ];
  systemd.services.sing-box = {
    wantedBy = [ ]; # 禁用默认启动

    path = with pkgs; [
      iproute2
      nftables
      bash
      jq
      # The unit's scripts and anything run by hand under its PATH should not
      # depend on text tools that other packages happen to pull in.
      gawk
      gnused
      findutils
      gnugrep
      diffutils
    ];
    preStart = ''
      # Always point rule_exts at the running generation: with dirty.lock set
      # the old link would outlive its store path and sing-box could not start.
      rm -f ''${STATE_DIRECTORY}/rule_exts;
      ln -sf ${templates}/rule_exts $STATE_DIRECTORY/rule_exts

      # ip-direct is read from the state directory so that the list can be
      # edited on the router: edit $STATE_DIRECTORY/ip-direct.json, then
      # `systemctl reload sing-box`. Seeded from the generation on a fresh
      # install only; a deployment leaves the file alone. It is a local
      # rule-set on purpose: a remote one is served from cache.db on reload
      # and restart, and only fetched again when its update_interval is up.
      [ -e $STATE_DIRECTORY/ip-direct.json ] || install -m 0600 ${templates}/rule_exts/ip-direct.json $STATE_DIRECTORY/

      dirty_lock_file="$STATE_DIRECTORY/dirty.lock"
      if [ -f "$dirty_lock_file" ]; then
        echo "$dirty_lock_file exist, config.json is not overrided."
      else
        rm -f $STATE_DIRECTORY/config.json
        CHINA_DNS_SERVER="$(head -n 1 ${PPPoEDNSServersFile} | tr -d \\\n)"
        sed "s/<CHINA-DNS-SERVER>/''${CHINA_DNS_SERVER:-119.29.29.29}/" \
            ${configFilePath} > $STATE_DIRECTORY/config.json

        # The secret is one JSON document. The fields of its hand-maintained
        # lines are merged into the skeletons of their line-* outbounds, and
        # every subscription becomes a group of outbounds with a selector
        # over them; see hack/merge-proxies.jq.
        jq --slurpfile proxies ${proxiesSecret} \
           -f ${./sing-box/hack/merge-proxies.jq} \
           $STATE_DIRECTORY/config.json > $STATE_DIRECTORY/config.json.tmp
        mv $STATE_DIRECTORY/config.json.tmp $STATE_DIRECTORY/config.json
      fi
    '';
    postStart = ''
      # setup route and nftables
      ${./sing-box/hack/intercept.sh} start
    '';
    serviceConfig = {
      # What hack/intercept.sh needs from the static ruleset and the network
      # configuration; the script has no defaults for these.
      Environment = [
        "PROXY_FWMARK=${tproxy.fwmark}"
        "PROXY_NFTABLE=${tproxy.nftable}"
        "FALLBACK_CHAIN=${tproxy.fallbackChain}"
        "LAN_IFACE=${config.netaddr.iface.lan.name}"
      ];
      StateDirectory = "sing-box";
      StateDirectoryMode = "0700";
      RuntimeDirectory = "sing-box";
      RuntimeDirectoryMode = "0700";
      ExecStart =
        let
          bin = lib.getExe pkgs.sing-box-prebuilt;
        in
        [
          # firstly, clean others definition
          ""

          # '-C /run/sing-box' specify merge-able json config files (array append, map key ignore...)
          "${bin} -D \${STATE_DIRECTORY} -C \${RUNTIME_DIRECTORY} run -c config.json"
        ];
      Restart = "on-failure";
      RestartSec = "10s";
      # sing-box re-reads the config files on SIGHUP and keeps the running
      # instance if the new config fails its check. preStart is not run, so the
      # on-disk config must already be up to date before reloading. The local
      # rule-sets are loaded again too, which is how an edit to ip-direct.json
      # takes effect.
      ExecReload = "${pkgs.coreutils}/bin/kill -HUP $MAINPID";
    };
    # ExecStopPost instead of ExecStop, so this also runs after a crash or a
    # failed start: fall back to direct forwarding and drop the policy route.
    postStop = ''
      ${./sing-box/hack/intercept.sh} stop
    '';
  };

  # 1. 首次启动触发路径单元（监控文件存在）
  systemd.paths.pppoe-sing-box-trigger = {
    description = "Monitor pppoe dns servers file to start sing-box";
    wantedBy = [ "multi-user.target" ];

    pathConfig = {
      PathExists = PPPoEDNSServersFile;
      Unit = "sing-box.service";
      MakeDirectory = false; # 不自动创建目录
    };
  };

  # 2. 文件变动监控路径单元（监控内容变化）
  systemd.paths.pppoe-sing-box-restart-trigger = {
    description = "Trigger restarting sing-box when pppoe dns servers changes";
    wantedBy = [ "multi-user.target" ];
    pathConfig = {
      PathChanged = PPPoEDNSServersFile; # 内容或元数据变化时触发
      Unit = "sing-box-restart.service"; # 指向重启服务
    };
  };

  # 3. 定义重启服务（实际执行重启操作）
  systemd.services.sing-box-restart = {
    description = "Restart sing-box on pppoe dns servers change";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${config.systemd.package}/bin/systemctl restart sing-box.service";
    };
  };
}
