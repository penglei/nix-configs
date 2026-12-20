#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

## sources
## https://github.com/Loyalsoldier/v2ray-rules-dat
## https://github.com/Loyalsoldier/geoip
## https://github.com/VPSDance/ai-proxy-rules

curl -4fsSkL -O https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/china-list.txt
# or(contains regex): https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/direct-list.txt

curl -4fsSkL -O https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/gfw.txt

# china ip range
curl -4fsSkL -O https://raw.githubusercontent.com/pexcn/daily/gh-pages/chnroute/chnroute.txt
curl -4fsSkL -O https://raw.githubusercontent.com/pexcn/daily/gh-pages/chnroute/chnroute6.txt

# AI services, as domains and addresses. It also lists the desktop apps by
# their process names; hack/build.sh drops those rules when it compiles the
# rule-set, because a rule-set with process rules makes sing-box look up the
# process behind every connection the router itself makes.
curl -4fsSkL -o site-ai.json https://cdn.jsdelivr.net/gh/VPSDance/ai-proxy-rules@main/rules/sing-box/global.json

# # https://github.com/Loyalsoldier/geoip/blob/release/text/cn.txt
# curl -4fsSkL https://raw.githubusercontent.com/Loyalsoldier/geoip/refs/heads/release/text/cn.txt
# #geoip里面的ipv6太精细，我们不需要如此高精度(地理位置)的判断
