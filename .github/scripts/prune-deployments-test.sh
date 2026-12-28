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
  "api --paginate repos/owner/name/deployments?per_page=100 --jq "*) [ ! -e "$WORK/outage" ] && cat "$WORK/listed" ;;
  "api -X POST repos/owner/name/deployments/"*"/statuses -f state=inactive") echo "stop $4" | grep -oE 'stop|[0-9]+' | paste -sd ' ' >> "$WORK/calls" ;;
  "api -X DELETE repos/owner/name/deployments/"*) [ ! -e "$WORK/refusal" ] && echo "delete ${4##*/}" >> "$WORK/calls" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$work/bin/gh"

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

: > "$work/listed"
expect "a repository without a deployment" 0 ""
printf 'mirror\t%s\n' 8 7 > "$work/listed"
expect "two deployments stay" 0 ""
printf '%s\n' $'mirror\t9' $'github-pages\t12' $'mirror\t100' $'mirror\t11' $'github-pages\t10' $'my place\t3' $'github-pages\t2' > "$work/listed"
expect "the oldest of each environment leave, by number and not by text" 0 "stop 2,delete 2,stop 9,delete 9"
touch "$work/refusal"
expect "a refused deletion is reported" 1 "stop 2"
rm "$work/refusal"
touch "$work/outage"
expect "a list that cannot be read is reported" 1 ""
[ "$failures" -eq 0 ]
