# Merge the sops document `sing-box/proxies` into a sing-box config.
#
#   jq --slurpfile proxies <decrypted document> -f merge-proxies.jq config.json
#
# The document is one JSON object with two kinds of entries:
#   <line>         the fields of a hand-maintained line, merged into the
#                  outbound skeleton tagged "line-<line>" (see outbounds.ncl)
#   subscriptions  reserved: {<subscription>: {<proxy>: outbound}}
#
# Every proxy of a subscription becomes an outbound named after the proxy. A
# proxy whose name is also that of a proxy of another subscription, or that of
# an outbound of the config, is named "line-<subscription>/<proxy>" instead.
# One selector "line-<subscription>" is added over the proxies of each
# subscription, the first proxy being the default, and "line-airport" is added
# as the selector over the subscriptions. They follow current-line in
# .outbounds, so that the dashboard lists them next to it. No subscription is
# known here by name: outbounds.ncl refers to the airport as "line-airport"
# only.
#
# "line-ai" is the selector over the airport's nodes of the AI regions, for
# the AI services, which not every region serves: select-ai in outbounds.ncl
# points at it. Its default is the first node of the first region.

# The AI regions, in the order of preference. A node belongs to a region when
# its name starts with it.
def ai_regions: ["日本", "新加坡", "美国"];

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
    | .key as $proxy
    | {subscription: $subscription, proxy: $proxy, outbound: (.value + {tag: $proxy})}
  ] as $entries
| [ .outbounds[].tag ] as $tags
| ($entries | group_by(.proxy) | map({key: .[0].proxy, value: length}) | from_entries) as $homonyms
| [
    $entries[]
    | . as $entry
    | .outbound.tag = (
        if $homonyms[$entry.proxy] == 1 and ($tags | index($entry.proxy) | not)
        then $entry.proxy
        else "line-\($entry.subscription)/\($entry.proxy)"
        end
      )
  ] as $nodes
| [
    $subscriptions
    | keys[]
    | . as $subscription
    | [$nodes[] | select(.subscription == $subscription) | .outbound.tag] as $members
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
| [
    ai_regions
    | to_entries[]
    | .key as $rank
    | .value as $region
    | $nodes[]
    | select(.proxy | startswith($region))
    | .outbound.tag
  ] as $ai_members
# Without a node of these regions there is nothing to choose: the AI services
# then follow the airport like the rest.
| {
    tag: "line-ai",
    type: "selector",
    outbounds: (if ($ai_members | length) > 0 then $ai_members else ["line-airport"] end),
    default: (if ($ai_members | length) > 0 then $ai_members[0] else "line-airport" end),
    interrupt_exist_connections: false
  } as $ai
| .outbounds |= (
    map(if $lines[.tag] then . * $lines[.tag] else . end) as $outbounds
    # after current-line, or at the end when the config has none
    | ([ $outbounds[].tag ] | index("current-line") // length - 1) as $after
    | $outbounds[:$after + 1]
      + [$airport] + [$ai] + $selectors + [$nodes[].outbound]
      + $outbounds[$after + 1:]
  )
