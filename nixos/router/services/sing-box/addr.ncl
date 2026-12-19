let lib = import "./lib.ncl" in
let macos = false in

if macos then
  {
    self_dns | default = 29753,
    tproxy | default = 0,
  }
else
  {
    self_dns | default = 29753,
    tproxy = 21012,
    # WAN-side ShadowTLS inbound for clients outside, see inbounds.ncl.
    # 0 disables it.
    shadowtls | default = 23491,
  }
