let lib = import "lib.ncl" in
let hk-alpha-site = {
  type = "shadowtls",
  version = 3,
  server = lib.placeholder "sing-box/hk-alpha/address",
  server_port = 443,
  password = lib.placeholder "main-password",
  tls = {
    enabled = true,
    server_name = lib.placeholder "sing-box/hk-alpha/shadowtls/server_name",
    utls = { enabled = true, fingerprint = "chrome", },
  },
}
in
let ss-wrapper = {
  type = "shadowsocks",
  method = "2022-blake3-aes-128-gcm",
  multiplex = {
    enabled = true, #复用连接，而不是每次都建新连接
  },
  password = lib.placeholder "main-password",
}
in
[
  {
    #internal bootstrap proxy, e.g. download rule_set from github
    tag = "bootstrap-proxy",
    type = "selector",
    outbounds = [
      "relay-to-hk-alpha",
      "hk-alpha-ss-on-shadowtls",
      "subscribes",
    ],
    default = "relay-to-hk-alpha",
  },
  {
    tag = "dns-proxy",
    type = "selector",
    outbounds = [
      "relay-to-hk-alpha",
      "subscribes",
    ],
    default = "relay-to-hk-alpha",
  },
  {
    tag = "ipv4-proxy",
    type = "selector",
    outbounds = [
      # subscribes
      "flowercloud-ss",

      #chains
      "relay-to-hk-alpha",

      #hk-alpha server
      "hk-alpha-ss-on-shadowtls",
    ],
    default = "flowercloud-ss",
    interrupt_exist_connections = false,
  },
  {
    tag = "ipv6-proxy",
    type = "selector",
    outbounds = [
      "relay-to-hk-alpha",
    ],
    default = "relay-to-hk-alpha",
    interrupt_exist_connections = false,
  },
  {
    tag = "subscribes",
    type = "selector",
    outbounds = [
      "flowercloud-ss",
      # "clashcloud-ss",
    ],
    default = "flowercloud-ss",
    interrupt_exist_connections = false,
  },

  ##relays {
  ##debug❯ ssh -o ProxyCommand='nc -X 5 -x "[::1]:23490" %h %p' x.x.x.x uname -a
  {
    tag = "relay-to-hk-alpha",
    detour = "_chain-hk-alpha-shadowtls",
  }
  & ss-wrapper,
  {
    tag = "_chain-hk-alpha-shadowtls",
    detour = "subscribes",
  }
  & hk-alpha-site,

  ##hk-alpha provides ipv4 only {
  (
    {
      tag = "hk-alpha-ss-on-shadowtls",
      detour = "_out-hk-alpha-shadowtls", # 绕道进行shadowtls包装传输
    }
    & ss-wrapper
  ),
  ({ tag = "_out-hk-alpha-shadowtls" } & hk-alpha-site),
  ##}

  #direct reference
  {
    tag = "out-direct",
    type = "direct",
  }
]
@ (import "./subscribes/a.ncl")
