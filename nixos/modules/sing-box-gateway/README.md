# Single-host TUN gateway

Nix supplies the unit, the public rule-set catalog and paths to two root-only
files. Keep the network description, policy and **the reasons for those
choices** in the encrypted profile, not in Nix, tests or generated scripts.

- `gateway/profile` is a **JSON5 string**. `config` is a sing-box configuration
  with one auto-routing TUN. `redirect.inbound` names the DNS listener by tag;
  `redirect.bypass` lists IPv4 resolvers exempt from redirection. The port and
  IPv4 route exclusions come from the listener and TUN, respectively. Local
  rule-set paths are `.srs` filenames relative to the catalog.
- `gateway/proxies` is a **JSON string** mapping names to values or outbound
  fragments. Inside `config`, `{"$ref": "name"}` substitutes a value verbatim.
  Sibling fields override top-level fields of a referenced object, so one node
  can be used with several tags or interfaces. References are not recursive.

Preserve the original JSON5 text when editing the profile: a JSON round trip
would drop comments. The service parses it at startup and writes only resolved,
strict JSON and network rules to its private runtime directory. Cleanup uses
that generation's recorded priorities even if the secrets have already changed.

Run the synthetic tests with Python and `json5` installed:

```sh
python3 -B -m unittest discover -s nixos/modules/sing-box-gateway
```
