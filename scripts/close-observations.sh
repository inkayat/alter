#!/usr/bin/env bash
# close-observations.sh <pr-number> [rule-id] - after a lesson PR merges, close the
# observation issues it names ("Observation: <issue URL>" in its body or commits)
# with a comment and the `promoted` label. Needs gh with issues:write; GH_REPO set.
set -u
pr=$1 rule=${2:-a learned rule}
: "${GH_REPO:?GH_REPO must name owner/repo}"
gh label create promoted --color 0e8a16 --description 'alter: became a learned rule' >/dev/null 2>&1 || true
gh pr view "$pr" --json body,commits -q '.body, (.commits[] | .messageHeadline, .messageBody)' \
  | grep -o "Observation: https://github.com/$GH_REPO/issues/[0-9]*" \
  | grep -o '[0-9]*$' | sort -u | while read -r n; do
      gh issue close "$n" --comment "Promoted to $rule by #$pr." >/dev/null && \
        gh issue edit "$n" --add-label promoted --remove-label recurred >/dev/null 2>&1
      printf 'closed observation #%s\n' "$n"
    done
