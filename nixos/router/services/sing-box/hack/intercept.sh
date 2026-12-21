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

# The LAN interface: its on-link subnets are the sources of the proxied packets.
LAN_IFACE=br-lan

lan_subnets() {
  # sed, not awk: the service unit's PATH has no awk.
  ip -4 route show proto kernel scope link dev ${LAN_IFACE} | sed -nE 's/^([0-9.]+\/[0-9]+) .*/\1/p'
}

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

  # The kernel's reverse-path check of a LAN packet follows the packet mark
  # once anything sets net.ipv4.conf.all.src_valid_mark; NetBird does when it
  # manages routes. The check looks up the LAN client's own address with the
  # proxy mark, finds it in PROXY_ROUTE_TABLE as a local route, and the packet
  # is dropped as a martian source before it reaches sing-box. Send the check
  # to the main table. It has to sit before the fwmark rule to be seen, and
  # it only matches traffic to the LAN, which the main table already carries.
  fwmark_pref=$(ip -4 rule show | sed -nE "s/^([0-9]+):.*fwmark ${PROXY_FWMARK} lookup ${PROXY_ROUTE_TABLE}/\1/p" | head -n 1)
  if (( ${fwmark_pref:-0} > 1 )); then
    for lan_subnet in $(lan_subnets); do
      if ! (ip -4 rule show | grep -qF "to ${lan_subnet} lookup main"); then
        ip -4 rule add pref $((fwmark_pref - 1)) to ${lan_subnet} lookup main
      fi
    done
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
  for lan_subnet in $(lan_subnets); do
    while ip -4 rule del to ${lan_subnet} lookup main 2>/dev/null; do true; done
  done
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
