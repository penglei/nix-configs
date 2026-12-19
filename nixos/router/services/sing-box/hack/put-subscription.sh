#!/usr/bin/env bash

#Store the proxies of one subscription in the sops document sing-box/proxies.
#
#❯ ./hack/subscribe.py <subscription body> | ./hack/put-subscription.sh <subscription>
#
#Only `subscriptions.<subscription>` of the document is replaced. The proxies
#are converted here and the router only reads the encrypted document, so this
#needs a sops key and runs on a machine that holds one. SECRETS_FILE points at
#another secrets file, for a try-out.

set -eu -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

#sops edit runs $SOPS_EDITOR on the decrypted file and encrypts the file back
#afterwards; this is that run, which puts the proxies into the decrypted file.
if [ "${1:-}" = "--decrypted" ]; then
	decrypted_file="$2"
	document=$(yq -o=json '.' "$decrypted_file" | jq -c \
		'.["sing-box"].proxies // {} | if type == "string" then fromjson else . end')
	updated=$(jq -c --arg name "$SOPS_SUBSCRIPTION" --slurpfile nodes "$SOPS_NODES" \
		'.subscriptions[$name] = $nodes[0]' <<<"$document")
	#Leaving the file as it is tells sops that nothing is to be written.
	if [ "$updated" == "$(jq -c . <<<"$document")" ]; then
		exit 0
	fi
	#The document is a string in the file; as a block it stays readable there.
	DOCUMENT="$(jq . <<<"$updated")" yq -i \
		'.["sing-box"].proxies = strenv(DOCUMENT) | .["sing-box"].proxies style="literal"' \
		"$decrypted_file"
	exit 0
fi

if [ "$#" -ne 1 ]; then
	echo "usage: $0 <subscription>" >&2
	exit 1
fi
subscription="$1"
if ! [[ "$subscription" =~ ^[A-Za-z0-9._-]+$ ]]; then
	echo "$0: the name of a subscription may only hold letters, digits, '.', '_' and '-': $subscription" >&2
	exit 1
fi

project_root=$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)
secrets_file="${SECRETS_FILE:-$project_root/secrets/secrets.yaml}"

nodes=$(mktemp)
trap 'rm -f "$nodes"' EXIT
cat >"$nodes"

#A subscription without a proxy must not replace the stored one.
if ! jq -e 'type == "object" and length > 0
            and all(.[]; type == "object" and (.type | type == "string"))' \
	"$nodes" >/dev/null 2>&1; then
	echo "$0: the input is not an object of proxies that each have a type; nothing is written" >&2
	exit 1
fi

#sops exits with 200 when the editor left the file as it was.
status=0
SOPS_SUBSCRIPTION="$subscription" SOPS_NODES="$nodes" \
	SOPS_EDITOR="$SCRIPT_DIR/put-subscription.sh --decrypted" \
	sops edit "$secrets_file" || status=$?
if [ "$status" -eq 200 ]; then
	echo "$subscription: already stored as is"
	exit 0
elif [ "$status" -ne 0 ]; then
	echo "$0: could not store the proxies of $subscription in $secrets_file" >&2
	exit "$status"
fi
echo "$subscription: $(jq 'length' "$nodes") proxies stored in ${secrets_file#"$project_root"/}"
