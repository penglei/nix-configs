#!/usr/bin/env bash

# NetBird management API request helper
#
#   netbird-api.sh [METHOD] PATH [JSON_BODY]
#
#   netbird-api.sh /api/peers
#   netbird-api.sh PUT /api/peers/<id> '{"name":"foo"}'
#
# The token is read from sops (netbird/admin-token), or from $NETBIRD_TOKEN.
# The API URL defaults to https://vnet.ybyte.org:6443 and can be overridden
# with $NETBIRD_API_URL.

set -euo pipefail

api_url="${NETBIRD_API_URL:-https://vnet.ybyte.org:6443}"
secrets_file="$(cd "$(dirname "$0")/.." && pwd)/secrets/secrets.yaml"

method=GET
case "${1:-}" in
  GET | POST | PUT | PATCH | DELETE)
    method="$1"
    shift
    ;;
esac

path="${1:-}"
if [[ -z "$path" ]]; then
  echo "usage: $0 [METHOD] PATH [JSON_BODY]" >&2
  exit 1
fi
if [[ "$path" != /* ]]; then
  path="/$path"
fi

body="${2:-}"

if [[ -n "${NETBIRD_TOKEN:-}" ]]; then
  token="$NETBIRD_TOKEN"
else
  # Keep the token in a variable: it never shows up in argv or in the output
  if ! token="$(sops -d --extract '["netbird"]["admin-token"]' "$secrets_file")"; then
    echo "failed to read netbird/admin-token from $secrets_file" >&2
    exit 1
  fi
fi
if [[ -z "$token" ]]; then
  echo "netbird/admin-token is empty" >&2
  exit 1
fi

args=(-sS -X "$method" -w '%{stderr}HTTP %{http_code}\n')
if [[ -n "$body" ]]; then
  args+=(-H 'Content-Type: application/json' --data-binary "$body")
fi

# Pass the token through a process substitution so it is not in curl's argv
# and cannot be seen in `ps`
curl "${args[@]}" -H @<(printf 'Authorization: Token %s\n' "$token") \
  "$api_url$path" | if [[ -t 1 ]] && command -v jq >/dev/null; then jq .; else cat; fi
