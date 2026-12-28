#!/usr/bin/env bash
set -euo pipefail

readonly KEPT=2
# shellcheck disable=SC2016
readonly QUERY='query($owner: String!, $name: String!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    deployments(first: 100, after: $endCursor) {
      pageInfo { hasNextPage endCursor }
      nodes { databaseId environment state }
    }
  }
}'

listed=$(gh api graphql --paginate -f owner="${GH_REPO%%/*}" -f name="${GH_REPO##*/}" -f query="$QUERY" \
  --jq '.data.repository.deployments.nodes[] | [.environment, .databaseId, .state] | @tsv')
superseded=$(sort -t $'\t' -k 1,1 -k 2,2nr <<< "$listed" | awk -F '\t' -v kept="$KEPT" '
  NF == 3 {
    online = $3 == "ACTIVE" || $3 == "SUCCESS"
    if (++seen[$1] > kept && !(online && !served[$1])) print $2
    if (online) served[$1] = 1
  }')
refused=0
while read -r id; do
  if [ -z "$id" ]; then
    continue
  fi
  if gh api -X POST "repos/$GH_REPO/deployments/$id/statuses" -f state=inactive > /dev/null \
    && gh api -X DELETE "repos/$GH_REPO/deployments/$id"; then
    echo "deleted $id"
  else
    echo "ERROR: $id stays" >&2
    refused=1
  fi
done <<< "$superseded"
exit "$refused"
