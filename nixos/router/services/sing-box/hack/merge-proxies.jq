# Merge the sops document `sing-box/proxies` into a sing-box config.
#
#   jq --slurpfile proxies <decrypted document> -f merge-proxies.jq config.json
#
# The document is one JSON object with two kinds of entries:
#   <line>         the fields of a hand-maintained line, merged into the
#                  outbound skeleton tagged "line-<line>" (see outbounds.ncl)
#   subscriptions  reserved: {<subscription>: {<proxy>: outbound}}
#
# Every proxy of a subscription becomes an outbound tagged
# "line-<subscription>/<proxy>", one selector "line-<subscription>" is added
# over them, the first proxy being the default, and "line-airport" is added as
# the selector over the subscriptions. No subscription is known here by name:
# outbounds.ncl refers to the airport as "line-airport" only.

# sing-box's field is the numeric server_port; a hand-maintained line writes
# `port`.
def server_ports:
  map_values(
    if type == "object" and has("port")
    then .server_port = (.port | tonumber) | del(.port)
    else . end
  );

# An absent document leaves the config as it is.
($proxies[0] // {}) as $document
| ($document.subscriptions // {}) as $subscriptions
| (
    $document
    | del(.subscriptions)
    | server_ports
    | with_entries(.key = "line-" + .key)
  ) as $lines
| [
    $subscriptions
    | to_entries[]
    | .key as $subscription
    | (.value | server_ports | to_entries[])
    | {tag: "line-\($subscription)/\(.key)"} + .value
  ] as $nodes
| [
    $subscriptions
    | keys[]
    | . as $subscription
    | [$nodes[].tag | select(startswith("line-\($subscription)/"))] as $members
    | {
        tag: "line-\($subscription)",
        type: "selector",
        outbounds: $members,
      }
      # A subscription without proxies cannot be selected from; leave default
      # out rather than point it at nothing.
      + (if ($members | length) > 0 then {default: $members[0]} else {} end)
      + {interrupt_exist_connections: false}
  ] as $selectors
# The airport is the subscriptions; the config refers to it by this one tag.
| {
    tag: "line-airport",
    type: "selector",
    outbounds: ($selectors | map(.tag)),
    default: $selectors[0].tag,
    interrupt_exist_connections: false
  } as $airport
| .outbounds |= (
    map(if $lines[.tag] then . * $lines[.tag] else . end)
    + $nodes
    + $selectors
    + [$airport]
  )
