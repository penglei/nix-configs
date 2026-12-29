"""Render and apply a single-host TUN profile inside the service runtime directory."""

import json
import os
import subprocess
import sys
import time
from ipaddress import IPv4Address, IPv4Network
from pathlib import Path

import json5


def resolve(value, proxies):
    """Substitute named values once. Object references allow per-use overrides."""
    if isinstance(value, list):
        return [resolve(v, proxies) for v in value]
    if not isinstance(value, dict):
        return value
    fields = {k: resolve(v, proxies) for k, v in value.items() if k != "$ref"}
    if "$ref" not in value:
        return fields
    base = proxies[value["$ref"]]
    return {**base, **fields} if fields else base


def render(profile, proxies, rule_dir):
    config = resolve(profile["config"], proxies)
    for rule in config["route"].get("rule_set", []):
        if rule["type"] == "local":
            name = rule["path"]
            if Path(name).name != name or not name.endswith(".srs"):
                raise ValueError("expected a rule set filename")
            rule["path"] = str(rule_dir / name)

    # Use the listener's actual port, not a second copy in the firewall policy.
    redirect = profile["redirect"]
    (inbound,) = (i for i in config["inbounds"] if i.get("tag") == redirect["inbound"])
    port = inbound["listen_port"]
    if type(port) is not int or not 1 <= port <= 65535:
        raise ValueError("invalid redirect port")
    bypass = "".join(
        f"    ip daddr {IPv4Address(ip)} accept\n" for ip in redirect["bypass"]
    )
    # The service runs as root. Exempt its upstream queries to avoid recursion.
    # Use an exclusive create: never merge with another instance's table.
    nft = f"""create table inet sing-box-gateway
table inet sing-box-gateway {{
  chain dns-redirect {{
    type nat hook output priority dstnat; policy accept;
    meta skuid 0 accept
{bypass}    udp dport 53 redirect to :{port}
    tcp dport 53 redirect to :{port}
  }}
}}
"""
    (tun,) = (
        i for i in config["inbounds"] if i["type"] == "tun" and i.get("auto_route")
    )
    routes = [str(IPv4Network(cidr)) for cidr in tun["route_exclude_address"]]
    table = tun.get("iproute2_table_index", 2022)
    return config, nft, {"table": str(table), "routes": routes}


def prepare(profile, proxies, rule_dir):
    config, nft, routes = render(
        json5.loads(profile.read_text(), allow_duplicate_keys=False),
        json.loads(proxies.read_text()),
        rule_dir,
    )
    Path("config.json").write_text(json.dumps(config, allow_nan=False))
    Path("redirect.nft").write_text(nft)
    Path("routes.json").write_text(json.dumps(routes))


def command(*args, data=None, check=True):
    # Neither argv nor diagnostics should contain the contents of the profile.
    return subprocess.run(
        args,
        input=data,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=check,
    ).stdout


def route_rules(plan, installed):
    priorities = {r["priority"] for r in installed}
    pref = min(r["priority"] for r in installed if str(r.get("table")) == plan["table"])
    for cidr in plan["routes"]:
        pref -= 1
        while pref in priorities:
            pref -= 1
        if pref <= 0:
            raise ValueError("no free rule priority")
        yield f"pref {pref} to {cidr} lookup main"


def start():
    # A simple service can reach ExecStartPost before the TUN is up. Excluded
    # destinations need higher-priority main-table rules for reverse path checks.
    plan = json.loads(Path("routes.json").read_text())
    for _ in range(10):
        installed = json.loads(command("ip", "-4", "-j", "rule", "show"))
        if any(str(r.get("table")) == plan["table"] for r in installed):
            break
        time.sleep(0.5)
    else:
        raise RuntimeError("TUN rules did not appear")
    rules = list(route_rules(plan, installed))
    # Record exact priorities before the batch: a partial failure still gets
    # cleaned up, without deleting other services' routes for the same prefixes.
    Path("undo.batch").write_text("".join(f"rule del {r}\n" for r in rules))
    command("ip", "-4", "-batch", "-", data="".join(f"rule add {r}\n" for r in rules))
    command("nft", "-f", "redirect.nft")
    Path("nft.installed").touch()


def stop():
    table = Path("nft.installed")
    undo = Path("undo.batch")
    try:
        if table.exists():
            command("nft", "destroy", "table", "inet", "sing-box-gateway")
            table.unlink()
    finally:
        if undo.exists():
            # Some rules may be absent after a partial start. Try every delete.
            command("ip", "-4", "-force", "-batch", str(undo), check=False)
            undo.unlink()


if __name__ == "__main__":
    action = sys.argv[1]
    try:
        os.chdir(os.environ["RUNTIME_DIRECTORY"])
        {"prepare": prepare, "start": start, "stop": stop}[action](
            *map(Path, sys.argv[2:])
        )
    except Exception as error:
        # JSON, address and subprocess errors may embed the original input.
        sys.exit(f"sing-box-gateway: {action} failed ({type(error).__name__})")
