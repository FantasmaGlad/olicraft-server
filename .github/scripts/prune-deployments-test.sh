#!/usr/bin/env bash
set -euo pipefail

prune=$(dirname "$(realpath "$0")")/prune-deployments.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export WORK="$work" PATH="$work/bin:$PATH" GH_REPO=owner/name
failures=0

mkdir "$work/bin"
cat > "$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "api graphql --paginate -f owner=owner -f name=name -f query="*"deployments(first: 100, after: \$endCursor)"*"hasNextPage endCursor"*)
    [ ! -e "$WORK/outage" ] && jq -r "${*: -1}" "$WORK/pages" ;;
  "api -X POST repos/owner/name/deployments/"*"/statuses -f state=inactive")
    id=${4%/statuses} && echo "stop ${id##*/}" >> "$WORK/calls" && [ ! -e "$WORK/locked-${id##*/}" ] ;;
  "api -X DELETE repos/owner/name/deployments/"*)
    [ ! -e "$WORK/refused-${4##*/}" ] && echo "delete ${4##*/}" >> "$WORK/calls" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$work/bin/gh"

list() {
  jq -nc '{data: {repository: {deployments: {nodes: [$ARGS.positional[] | split(":")
    | {environment: .[0], databaseId: (.[1] | tonumber), state: .[2], id: "node", task: "deploy", ref: "main"}]}}}}' --args "$@"
}

expect() {
  local name=$1 wanted_code=$2 wanted=$3 code=0
  : > "$work/calls"
  "$prune" > /dev/null 2>&1 || code=$?
  if [ "$code" = "$wanted_code" ] && [ "$(paste -sd ',' "$work/calls")" = "$wanted" ]; then
    echo "OK $name"
  else
    echo "ERROR $name: $code $(paste -sd ',' "$work/calls")"
    failures=$((failures + 1))
  fi
}

list > "$work/pages"
expect "a repository without a deployment" 0 ""
list mirror:8:ACTIVE mirror:7:INACTIVE > "$work/pages"
expect "two deployments stay" 0 ""
list "my place:9:INACTIVE" pages:12:ACTIVE "my place:100:ACTIVE" "my place:11:INACTIVE" pages:10:INACTIVE > "$work/pages"
list other:3:ACTIVE pages:2:INACTIVE >> "$work/pages"
expect "the oldest of each environment leave, on every page, by number" 0 "stop 9,delete 9,stop 2,delete 2"
list pages:30:FAILURE pages:20:ERROR pages:10:ACTIVE pages:5:SUCCESS pages:4:INACTIVE > "$work/pages"
expect "the deployment that is online stays behind two failures" 0 "stop 5,delete 5,stop 4,delete 4"
list pages:30:IN_PROGRESS pages:20:ACTIVE pages:10:SUCCESS > "$work/pages"
expect "one deployment online is enough" 0 "stop 10,delete 10"
list mirror:9:ACTIVE mirror:8:INACTIVE mirror:7:INACTIVE mirror:6:INACTIVE mirror:5:INACTIVE > "$work/pages"
touch "$work/refused-7" "$work/locked-6"
expect "a refusal is reported and does not hold the others" 1 "stop 7,stop 6,stop 5,delete 5"
rm "$work/refused-7" "$work/locked-6"
touch "$work/outage"
expect "a list that cannot be read is reported" 1 ""
[ "$failures" -eq 0 ]
