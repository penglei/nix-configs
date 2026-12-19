#!/usr/bin/env bash

#This script is used for debugging.

set -eu -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$SCRIPT_DIR"/..

mkdir -p outputs

cp -r templates/* outputs

main_config="outputs/config.json"
project_root=$(git rev-parse --show-toplevel)

function replace_from_secrets() {
	local key_path="$1"
	local placeholder="<PLACEHOLDER:${key_path}>"
	local yq_key_path
	yq_key_path=$(printf '%s' "$key_path" | tr "/" ".")
	local value
	value=$(sops -d "${project_root}/secrets/secrets.yaml" | yq ".${yq_key_path}")

	sed -i "s,$placeholder,$value,g" $main_config
}

function rawreplace_from_secrets() {
	local key_path="$1"
	local placeholder="\"<RAW-PLACEHOLDER:${key_path}>"\"
	local yq_key_path
	yq_key_path=$(printf '%s' "$key_path" | tr "/" ".")
	local value
	value=$(sops -d "${project_root}/secrets/secrets.yaml" | yq ".${yq_key_path}")
	sed -i "s,$placeholder,$value,g" $main_config
}

replace_from_secrets "main-password"

replace_from_secrets "sing-box/hk-alpha/address"
replace_from_secrets "sing-box/hk-alpha/shadowtls/server_name"


# Merge the JSON document at the key path into the outbounds, the way the
# service's preStart does.
function merge_proxies_from_secrets() {
	local key_path="$1"
	local value
	#The document is a JSON string in the YAML file; the string may be quoted
	#or written as a block, so it is read as JSON rather than by its key path.
	value=$(sops -d "${project_root}/secrets/secrets.yaml" | yq -o=json '.' |
		jq -r --arg key "$key_path" 'getpath($key | split("/"))')
	jq --slurpfile proxies <(printf '%s' "$value") \
		-f hack/merge-proxies.jq "$main_config" >"$main_config.tmp"
	mv "$main_config.tmp" "$main_config"
}

merge_proxies_from_secrets "sing-box/proxies"

echo "render completed."
