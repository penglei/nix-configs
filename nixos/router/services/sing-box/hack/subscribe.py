#!/usr/bin/env python3
"""Convert a proxy subscription into nodes for the sops document sing-box/proxies.

stdin holds the subscription as the server sends it, a base64 body or plain
lines. stdout gets the JSON object {<proxy name>: <sing-box outbound>} that
hack/put-subscription.sh stores as subscriptions.<name>. The entries that tell
about the plan's traffic or expiry date instead of a proxy are skipped.
"""

import base64
import json
import re
import sys
from urllib.parse import unquote, urlsplit

# Entry names that start with one of these tell about the plan, not a proxy.
PLAN_ENTRY = re.compile(r"traffic|expire|剩余|流量|到期|过期|套餐|重置|官网|公告", re.IGNORECASE)

# sing-box implements only these SIP003 plugins.
PLUGINS = {
    "simple-obfs": "obfs-local",
    "obfs-local": "obfs-local",
    "v2ray-plugin": "v2ray-plugin",
}


def b64decode(text):
    """Decode base64 written with the url-safe alphabet and any padding."""
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4)).decode("utf-8")


def links(body):
    """Return the proxy links of a subscription body."""
    compact = "".join(body.split())
    if "://" not in compact:
        try:
            body = b64decode(compact)
        except (ValueError, UnicodeDecodeError):
            pass
    link_start = re.compile(r"\w[\w+.-]*://")
    return [line.strip() for line in body.splitlines() if link_start.match(line.strip())]


def split_userinfo(userinfo):
    """Return method and password of a userinfo, base64 or plain (SIP002)."""
    userinfo = unquote(userinfo)
    try:
        decoded = b64decode(userinfo)
    except (ValueError, UnicodeDecodeError):
        decoded = ""
    method, _, password = (decoded if ":" in decoded else userinfo).partition(":")
    return unquote(method), unquote(password)


def parse_plugin(query):
    """Return the sing-box plugin and options of a SIP003 plugin parameter.

    The parameters are separated by `&` or `;`. A provider may also pack the
    options into the plugin value: plugin=simple-obfs%3Bobfs%3Dhttp.
    """
    params = {}
    for part in re.split(r"[&;]", unquote(query)):
        key, separator, value = part.partition("=")
        if separator:
            params[key] = value
    if "plugin" not in params:
        return None
    plugin = params["plugin"]
    if plugin not in PLUGINS:
        raise ValueError(f"plugin {plugin} is not supported by sing-box")
    options = ";".join(f"{key}={value}" for key, value in params.items() if key != "plugin")
    return PLUGINS[plugin], options


def userinfo_of(url):
    """Return the userinfo of a URL; urlsplit cuts it at its first ':'."""
    return ":".join(filter(None, [url.username, url.password]))


def parse_ss(link):
    """Return the name and the sing-box outbound of an ss:// link (SIP002)."""
    url = urlsplit(link)
    if "@" not in url.netloc:
        # The legacy form: ss://<base64 of method:password@host:port>#name
        url = urlsplit("ss://" + b64decode(url.netloc) + "#" + url.fragment)
    method, password = split_userinfo(userinfo_of(url))
    outbound = {
        "type": "shadowsocks",
        "server": url.hostname,
        "server_port": url.port,
        "method": method,
        "password": password,
    }
    plugin = parse_plugin(url.query)
    if plugin is not None:
        outbound["plugin"], outbound["plugin_opts"] = plugin
    name = unquote(url.fragment)
    return name or f"{url.hostname}:{url.port}", outbound


def name_of(link):
    return unquote(link.partition("#")[2])


def main():
    nodes = {}
    for link in links(sys.stdin.read()):
        if not link.lower().startswith("ss://"):
            scheme = link.partition("://")[0]
            print(f"skipped, {scheme}:// is not handled: {name_of(link)}", file=sys.stderr)
            continue
        try:
            name, outbound = parse_ss(link)
        except ValueError as error:
            print(f"skipped, {error}: {name_of(link)}", file=sys.stderr)
            continue
        if PLAN_ENTRY.match(name):
            print(f"plan: {name}", file=sys.stderr)
            continue
        base = name
        count = 2
        while name in nodes:
            name = f"{base} ({count})"
            count += 1
        nodes[name] = outbound
    if not nodes:
        print("no proxy found in the subscription", file=sys.stderr)
        return 1
    json.dump(nodes, sys.stdout, ensure_ascii=False, indent=2)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
