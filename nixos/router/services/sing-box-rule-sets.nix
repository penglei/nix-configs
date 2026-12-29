# Compile the public data catalog. The consumer selects rules at runtime.
{
  runCommand,
  sing-box-prebuilt,
  jq,
}:

runCommand "sing-box-rule-sets"
  {
    nativeBuildInputs = [
      sing-box-prebuilt
      jq
    ];
  }
  ''
    mkdir -p "$out"
    compile_cidrs() {
      jq -Rs '{version: 1, rules: [{ip_cidr: (split("\n")
        | map(select(length > 0 and (startswith("#") | not))))}]}' "$1" > rules.json
      sing-box rule-set compile rules.json -o "$out/$2.srs"
    }
    compile_cidrs ${./data/chnroute.txt} chnroute
    compile_cidrs ${./data/chnroute6.txt} chnroute6
    sing-box rule-set compile ${./data/site-ai.json} -o "$out/site-ai.srs"
  ''
