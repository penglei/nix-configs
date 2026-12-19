.PHONY: build rsync subscribe

SHELL=bash

build:
	@./hack/build.sh

#render a ad-hoc config in local for debugging or developing
render: build
	@./hack/render.sh

#fetch a subscription and store its proxies in the sops document sing-box/proxies
#
#❯ make subscribe NAME=flowercloud URL='https://…'
NAME ?=
URL ?=
subscribe:
	@if [ -z "$(NAME)" ] || [ -z "$(URL)" ]; then \
		echo "usage: make subscribe NAME=<subscription> URL=<url>"; exit 1; \
	fi
	@set -o pipefail; curl -fsSL "$(URL)" | python3 hack/subscribe.py | ./hack/put-subscription.sh "$(NAME)"

#sync rendered output to a server
#
#[root@router:~]# systemctl stop pppoe-sing-box-trigger.path
#[root@router:~]# systemctl stop sing-box
#❯ cd ~/sing-box
#❯ ./hack/run.sh
SERVER ?= router
rsync: render
	@rsync -avh ./outputs/* hack $(SERVER):~/sing-box/ \
	--exclude .direnv --include='**.gitignore' --filter=':- .gitignore' --delete-after
