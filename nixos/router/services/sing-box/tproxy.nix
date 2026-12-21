# What the static nftables ruleset (../nft-rules.nix) and the runtime script of
# the sing-box service (hack/intercept.sh) have to agree on. The service unit
# hands these to the script through its environment.
{
  fwmark = "0x77";
  port = "21012";
  nftable = "global-proxy";
  fallbackChain = "sing-box-down";
}
