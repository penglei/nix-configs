#!/usr/bin/env bash

# Policy routing for the sing-box tproxy path, plus the runtime rule that keeps
# the LAN online while sing-box is down. The static ruleset is declarative and
# lives in ../nft-rules.nix (reloaded by the nftables unit).

set -euo pipefail

action="${1-start}"

PROXY_FWMARK=0x77

PROXY_ROUTE_TABLE=100

PROXY_NFTABLE=global-proxy

# The prerouting chain sends every proxied LAN flow to sing-box, the only
# listener on the tproxy port, so without sing-box those packets are dropped.
# The ruleset jumps to FALLBACK_CHAIN right before its tproxy rules; a single
# `accept` in that chain turns the proxy off and forwards those flows directly.
FALLBACK_CHAIN="sing-box-down"

# The chain belongs to the declarative ruleset and is briefly absent while
# nftables reloads, which can coincide with these hooks; that is not an error.
proxy_up() {
  nft flush chain inet ${PROXY_NFTABLE} ${FALLBACK_CHAIN} 2>/dev/null || true
}

proxy_down() {
  proxy_up
  nft add rule inet ${PROXY_NFTABLE} ${FALLBACK_CHAIN} counter accept 2>/dev/null || true
}

start_intercept() {

  #  [family] [action][type][ gateway ] [table]
  ip -4 route replace local default dev lo table ${PROXY_ROUTE_TABLE}
  if ! (ip -4 rule show | grep -q ${PROXY_ROUTE_TABLE}); then
    ip -4 rule add from all fwmark ${PROXY_FWMARK} lookup ${PROXY_ROUTE_TABLE}
  fi

  ip -6 route replace local default dev lo table ${PROXY_ROUTE_TABLE}
  if ! (ip -6 rule show | grep -q ${PROXY_ROUTE_TABLE}); then
    ip -6 rule add from all fwmark ${PROXY_FWMARK} lookup ${PROXY_ROUTE_TABLE}
  fi

  proxy_up
}

stop_intercept() {

  # Runs from ExecStopPost so it also covers a crash or a failed start.
  proxy_down

  ip -6 route del local default dev lo table $PROXY_ROUTE_TABLE || true
  if (ip -6 rule show | grep -q $PROXY_ROUTE_TABLE); then
    ip -6 rule del from all fwmark ${PROXY_FWMARK} lookup $PROXY_ROUTE_TABLE
  fi

  ip -4 route del local default dev lo table $PROXY_ROUTE_TABLE || true
  if (ip -4 rule show | grep -q $PROXY_ROUTE_TABLE); then
    ip -4 rule del from all fwmark ${PROXY_FWMARK} lookup $PROXY_ROUTE_TABLE
  fi
}

case "$action" in
start)
  start_intercept
  ;;
stop)
  stop_intercept
  ;;
esac
