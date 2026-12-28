#!/usr/bin/env bash
set -euo pipefail

readonly KEPT=2

deployments=$(gh api --paginate "repos/${GH_REPO:?}/deployments?per_page=100" --jq '.[] | "\(.environment)\t\(.id)"')
superseded=$(sort -t $'\t' -k 1,1 -k 2,2nr <<< "$deployments" | awk -F '\t' -v kept="$KEPT" 'NF == 2 && ++seen[$1] > kept { print $2 }')
while read -r id; do
  if [ -n "$id" ]; then
    gh api -X POST "repos/$GH_REPO/deployments/$id/statuses" -f state=inactive > /dev/null
    gh api -X DELETE "repos/$GH_REPO/deployments/$id"
    echo "deleted $id"
  fi
done <<< "$superseded"
