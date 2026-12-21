#!/usr/bin/env bash

# Gives dnsmasq the address of the NetBird client's DNS server. That server
# answers only the names of the NetBird domain and listens on the client's own
# address, which changes whenever the account's range is reallocated, so the
# address is read from the interface on every run. dnsmasq re-reads the file
# on reload, so it is only reloaded when the address differs.

set -euo pipefail

: "${NETBIRD_IFACE:?not set}" "${NETBIRD_DNS_DOMAIN:?not set}" "${NETBIRD_DNS_UPSTREAM_FILE:?not set}"

# The client may still be connecting right after either service started, and
# the interface itself only exists once it has.
address=""
for _ in $(seq 1 30); do
  address=$(ip -4 -o addr show dev "${NETBIRD_IFACE}" scope global 2>/dev/null \
    | sed -nE 's/^.* inet ([0-9.]+)\/.*/\1/p' | head -n 1 || true)
  [ -n "${address}" ] && break
  sleep 1
done
[ -n "${address}" ] || { echo "no IPv4 address on ${NETBIRD_IFACE} yet" >&2; exit 1; }

line="server=/${NETBIRD_DNS_DOMAIN}/${address}@${NETBIRD_IFACE}"
if [ -f "${NETBIRD_DNS_UPSTREAM_FILE}" ] \
    && [ "$(head -n 1 "${NETBIRD_DNS_UPSTREAM_FILE}")" = "${line}" ]; then
  exit 0
fi

# Replaced as a whole, so dnsmasq never reads a half-written file; readable
# by the dnsmasq user, which re-reads it on reload.
tmp="$(mktemp "${NETBIRD_DNS_UPSTREAM_FILE}.XXXXXX")"
printf '%s\n' "${line}" > "${tmp}"
chmod 0644 "${tmp}"
mv -f "${tmp}" "${NETBIRD_DNS_UPSTREAM_FILE}"

if systemctl is-active --quiet dnsmasq.service; then
  systemctl reload dnsmasq.service
fi
echo "dnsmasq now resolves ${NETBIRD_DNS_DOMAIN} at ${address}"
