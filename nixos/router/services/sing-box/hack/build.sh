#!/usr/bin/env bash

set -eu -o pipefail
shopt -s nullglob

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_PATH}/.." || return

out="${1:-templates}"
mkdir -p "$out"/rule_exts

#extension="${filename##*.}"
#filename="${filename%.*}"

extra_srcs=()

function echo_gateway_addr() {
  if [ -n "${GATEWAY_ADDR:-}" ]; then
    echo "value.gateway_addr = \"${GATEWAY_ADDR}\"",
  fi
}

function echo_dashboard_path() {
  if [ -n "${DASHBOARD_PATH:-}" ]; then
    echo "value.dashboard_path = \"${DASHBOARD_PATH}\"",
  fi
}

function echo_china_dns_server() {
  if [ -n "${CHINA_DNS_SERVER:-}" ]; then
    echo "value.china_dns = \"${CHINA_DNS_SERVER}\"",
  fi
}

# The ports sing-box listens on, as a JSON object from ports.nix, become
# `value.<name>_port`.
function echo_ports() {
  if [ -n "${PORTS_JSON:-}" ]; then
    jq -r 'to_entries[] | "value." + (.key | ascii_downcase) + "_port = " + (.value | tostring) + ","' <<<"${PORTS_JSON}"
  fi
}

ncl_temp_file=$(mktemp "$out/ncl.XXXXXX")
cat <<EOF >"$ncl_temp_file"
{
   $(echo_gateway_addr)
   $(echo_dashboard_path)
   $(echo_china_dns_server)
   $(echo_ports)
}
EOF

extra_srcs+=("$ncl_temp_file")

nickel export config.ncl "${extra_srcs[@]}" >"$out"/config.json
rm "$ncl_temp_file"

for f in rule_exts/*.ncl; do
  filename="${f%.*}"
  nickel export "$f" >"$out"/"$filename".json
done

# Binary rule-sets compiled from the data files of ../data: the ones nftables
# reads (one suffix per line for the domain lists, one CIDR per line for
# chnroute), and site-ai.json, which is already a source rule-set.
SING_BOX="${SING_BOX:-sing-box}"
data_dir="${DATA_DIR:-../data}"
source_json=$(mktemp "$out/rule-set.XXXXXX")

# compile_rule_set <tag> <field> <file>...
function compile_rule_set() {
  local tag="$1" field="$2"
  shift 2
  cat "$@" | jq -Rs --arg field "$field" '
    {version: 1, rules: [{($field): (split("\n")
      | map(select(length > 0 and (startswith("#") | not))))}]}
  ' >"$source_json"
  "$SING_BOX" rule-set compile "$source_json" -o "$out/rule_exts/$tag.srs"
}

compile_rule_set china-list domain_suffix \
  "$data_dir/china-list.txt" "$data_dir/china-list-manual.txt"
compile_rule_set gfw-list domain_suffix "$data_dir/gfw.txt"
compile_rule_set chnroute ip_cidr "$data_dir/chnroute.txt"
compile_rule_set chnroute6 ip_cidr "$data_dir/chnroute6.txt"

# site-ai lists the desktop apps by process name too. sing-box turns on the
# process lookup for every connection from the router itself as soon as one
# rule-set has a process rule, and nothing on the router runs those apps, so
# the rules are dropped before compiling.
jq '{version: .version, rules: (.rules | map(
  select(has("process_name") or has("process_path") or has("process_path_regex") | not)))}' \
  "$data_dir/site-ai.json" >"$source_json"
"$SING_BOX" rule-set compile "$source_json" -o "$out/rule_exts/site-ai.srs"
rm "$source_json"


echo "build completed."
