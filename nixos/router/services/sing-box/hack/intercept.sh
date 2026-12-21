#!/usr/bin/env bash

# Policy routing for the sing-box tproxy path, plus the runtime rule that keeps
# the LAN online while sing-box is down. The static ruleset is declarative and
# lives in ../nft-rules.nix (reloaded by the nftables unit).

set -euo pipefail

action="${1-start}"

# Set by the service unit from tproxy.nix and the network configuration, so
# that this script and the static ruleset cannot drift apart. FALLBACK_CHAIN
# belongs to that ruleset, which jumps to it right before its tproxy rules: a
# single `accept` there turns the proxy off and forwards those flows directly,
# which is what keeps the LAN online while sing-box is down.
: "${PROXY_FWMARK:?not set}" "${PROXY_NFTABLE:?not set}" \
  "${FALLBACK_CHAIN:?not set}" "${LAN_IFACE:?not set}"

PROXY_ROUTE_TABLE=100

# The highest ip rule preference below $1 that no rule uses.
free_pref_below() {
  local p=$(( $1 - 1 ))
  while (ip -4 rule show | grep -q "^${p}:"); do
    p=$(( p - 1 ))
  done
  (( p >= 1 )) && echo "${p}"
}

lan_subnets() {
  ip -4 route show proto kernel scope link dev ${LAN_IFACE} | sed -nE 's/^([0-9.]+\/[0-9]+) .*/\1/p'
  # NetBird peers reach sing-box through wt0 rather than the LAN, e.g. when
  # this router is their exit node. Their addresses are in NetBird's range.
  echo 100.64.0.0/10
}

# Ask the kernel what it asks of a LAN packet when the reverse-path check
# follows the packet mark (see start_intercept): is the client's address
# routed back out of the LAN? Anything but that means the kernel drops the
# packet before sing-box sees it, and nothing else reports it.
check_lan_sources() {
  local lan_host result
  for lan_host in $(ip -4 neigh show dev "${LAN_IFACE}" \
      | sed -nE '/ (FAILED|INCOMPLETE)$/d; s/^([0-9.]+) .*/\1/p'); do
    if result=$(ip route get "${lan_host}" from "${lan_host}" iif "${LAN_IFACE}" mark "${PROXY_FWMARK}" 2>&1) \
        && [[ "${result}" == *" dev ${LAN_IFACE} "* ]]; then
      continue
    fi
    echo "WARNING: LAN packets may be dropped before they reach sing-box: routing back to ${lan_host} with mark ${PROXY_FWMARK} gives: ${result}" >&2
    return
  done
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
  # Matched exactly: another rule may hold the table's number in its text
  # (e.g. "to 100.64.0.0/10 lookup main").
  if ! (ip -4 rule show | grep -qE "fwmark ${PROXY_FWMARK} lookup ${PROXY_ROUTE_TABLE}\$"); then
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
        lan_pref=$(free_pref_below "${fwmark_pref}") \
          || { echo "no free ip rule preference below ${fwmark_pref}" >&2; exit 1; }
        ip -4 rule add pref "${lan_pref}" to ${lan_subnet} lookup main
      fi
    done
  fi

  ip -6 route replace local default dev lo table ${PROXY_ROUTE_TABLE}
  if ! (ip -6 rule show | grep -qE "fwmark ${PROXY_FWMARK} lookup ${PROXY_ROUTE_TABLE}\$"); then
    ip -6 rule add from all fwmark ${PROXY_FWMARK} lookup ${PROXY_ROUTE_TABLE}
  fi

  proxy_up

  check_lan_sources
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
