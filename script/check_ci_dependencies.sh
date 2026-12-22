#!/usr/bin/env bash
# Check additions in the GitHub dependency graph for the exact revision range.
set -euo pipefail

event="${GITHUB_EVENT_PATH:?GitHub event payload is required}"
repository="${GITHUB_REPOSITORY:?GitHub repository is required}"
if [[ "${GITHUB_EVENT_NAME:-}" == workflow_dispatch ]]; then
    head="${GITHUB_SHA:?Manual workflow run requires the selected revision}"
    base="$(git rev-parse --verify --end-of-options "$head^1")"
else
    base="$(jq -er '.pull_request.base.sha // .before' "$event")"
    head="$(jq -er '.pull_request.head.sha // .after' "$event")"
fi
commit_pattern='^[0-9a-f]{40}$'
if [[ ! "$base" =~ $commit_pattern || ! "$head" =~ $commit_pattern ||
      "$base" != *[1-9a-f]* || "$head" != *[1-9a-f]* ]]; then
    echo "Dependency review requires two valid commit IDs" >&2
    exit 1
fi

endpoint="repos/$repository/dependency-graph/compare/$base...$head"
read_page() {
    local page="$1" response headers delay
    for delay in 0 5 10 20 40; do
        if (( delay > 0 )); then
            sleep "$delay"
        fi
        response="$(gh api --include "$endpoint?per_page=100&page=$page")" || return 1
        response="${response//$'\r'/}"
        if [[ "$response" != *$'\n\n'* ]]; then
            echo "Missing dependency graph response headers" >&2
            return 1
        fi
        headers="${response%%$'\n\n'*}"
        if ! grep -qiE '^x-github-dependency-graph-snapshot-warnings:[[:space:]]*[^[:space:]]' <<< "$headers"; then
            printf '%s\n' "$response"
            return 0
        fi
        echo "GitHub reported incomplete dependency graph snapshots" >&2
    done
    return 1
}

added_count=0
for (( page = 1; ; page += 1 )); do
    response="$(read_page "$page")"
    headers="${response%%$'\n\n'*}"
    body="${response#*$'\n\n'}"
    added="$(jq -e '
        if type == "array" and all(.[]; .change_type == "added" or .change_type == "removed")
        then map(select(.change_type == "added"))
        else error("Invalid dependency graph compare data") end
    ' <<< "$body")"
    jq '.[] | {manifest, name, version, vulnerabilities}' <<< "$added"
    if ! jq -e 'all(.[]; .vulnerabilities | type == "array" and length == 0)' <<< "$added" >/dev/null; then
        echo "An added dependency has an advisory or incomplete advisory data" >&2
        exit 1
    fi
    added_count=$((added_count + $(jq length <<< "$added")))
    if ! grep -qiE '^link:.*rel="next"' <<< "$headers"; then
        break
    fi
done
printf 'Reviewed %s dependency additions\n' "$added_count"
