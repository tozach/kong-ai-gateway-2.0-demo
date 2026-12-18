#!/usr/bin/env bash
# Use case 9: Namespaces + federated management - demo script
#
# One AI Gateway, three owners, three kongctl namespaces:
#   platform-team  providers, auth strategy, global metrics   (protected)
#   team-a         models, policies, MCP server
#   team-b         consumers, consumer groups, shared model
#
# THIS SCRIPT NEVER APPLIES, SYNCS OR DELETES ANYTHING. Every step is a
# `kongctl plan` (a read-only preview) written to a temp directory, so it is
# safe to run live. Run it after use cases 1-8 have been applied.
#
# Needs kongctl v1.23.0+ (federated ownership of AI Gateway children).
set -uo pipefail
: "${KONNECT_TOKEN:?source 00-setup.sh first}"
: "${AI_GATEWAY_ID:?}"; : "${PLATFORM_NS:?}"; : "${TEAM_A_NS:?}"; : "${TEAM_B_NS:?}"

cd "$(dirname "$0")/.."
PLAN_DIR="$(mktemp -d)"
echo "(plans are written to $PLAN_DIR - nothing is applied)"
echo

PLATFORM_FILES=(-f platform/00-platform.yaml -f platform/05-observability.yaml)
TEAM_A_FILES=(-f team-a/01-multi-model-routing.yaml -f team-a/02-failover.yaml
              -f team-a/03-token-cost-mgmt.yaml -f team-a/04-guardrails.yaml
              -f team-a/06-mcp-server.yaml)
TEAM_B_FILES=(-f team-b/07-consumer-rate-limits.yaml -f team-b/08-consumer-groups.yaml)

# Plan one team's COMPLETE set of files in sync mode, guarded by
# --require-namespace so the plan fails if any file resolves to another
# namespace. All of a team's files must be planned together: sync treats the
# files as that namespace's full desired state, and a collection declared in
# one file (e.g. ai_gateway_models) would otherwise look like a deletion of the
# models declared in the team's other files.
plan_team() {
  local label="$1" ns="$2"; shift 2
  echo "=== $label (namespace: $ns) - sync plan, complete file set ==="
  kongctl plan --mode sync "$@" --require-namespace="$ns" \
    --output-file "$PLAN_DIR/$label.json" --pat "$KONNECT_TOKEN"
  kongctl diff --plan "$PLAN_DIR/$label.json" --pat "$KONNECT_TOKEN" || true
  echo
}

echo "##### 1) Each team plans ONLY its own namespace #####"
plan_team platform "$PLATFORM_NS" "${PLATFORM_FILES[@]}"
plan_team team-a   "$TEAM_A_NS"   "${TEAM_A_FILES[@]}"
plan_team team-b   "$TEAM_B_NS"   "${TEAM_B_FILES[@]}"
echo "Expect: no changes in each (everything was applied by use cases 1-8). Three"
echo "teams, one AI Gateway, three independent plans that cannot see each other."
echo

echo "##### 2) Guardrail: team-b's files, but told to expect team-a's namespace #####"
echo "(This SHOULD be refused - --require-namespace catches a file that resolves"
echo " to a namespace other than the one the pipeline was told to expect.)"
if kongctl plan --mode sync "${TEAM_B_FILES[@]}" --require-namespace="$TEAM_A_NS" \
     --output-file "$PLAN_DIR/guardrail.json" --pat "$KONNECT_TOKEN"; then
  echo ">>> UNEXPECTED: the plan was accepted. Check your kongctl version and flags."
else
  echo ">>> Refused, as intended. A CI job for team-a can't be pointed at team-b's config."
fi
echo

echo "##### 3) Isolation: team-a declares ZERO models - what would sync delete? #####"
kongctl plan --mode sync -f federated/09-team-a-empty-models.yaml \
  --require-namespace="$TEAM_A_NS" --output-file "$PLAN_DIR/isolation.json" \
  --pat "$KONNECT_TOKEN"
kongctl diff --plan "$PLAN_DIR/isolation.json" --pat "$KONNECT_TOKEN" || true
echo
echo "Expect: ONLY team-a's models in the delete list. team-b's consumer-demo-model"
echo "is on the same gateway but a different namespace, so it is not in the plan."
echo

echo "##### 4) Protection: try to sync away the platform team's providers #####"
kongctl plan --mode sync -f federated/09-platform-empty-providers.yaml \
  --require-namespace="$PLATFORM_NS" --output-file "$PLAN_DIR/protected.json" \
  --pat "$KONNECT_TOKEN" || true
echo
echo "Expect: the providers are NOT deletable while protected: true is set"
echo "(platform/00-platform.yaml). Removing them takes a deliberate, reviewed step"
echo "- flip protection off, apply, then delete."
echo

echo "Observation: one AI Gateway, three owners. Namespaces give each team its own"
echo "plan/sync/delete boundary, --require-namespace makes the boundary enforceable"
echo "in CI, and protected: true shields the shared platform pieces. Note this is an"
echo "ownership boundary for declarative config, not access control: it doesn't stop"
echo "someone with a PAT from calling the API directly, and deleting the AI Gateway"
echo "itself still removes every child in every namespace."
echo
echo "Plans are in $PLAN_DIR - delete that folder when you're done."
