#!/usr/bin/env bash
# Tears down the demo in two phases:
#
#   1) kongctl delete, ONE NAMESPACE AT A TIME - removes every AI Gateway
#      object this kit created via kongctl's declarative "delete" command,
#      pointed at the SAME YAML files used to create them. Because each team
#      owns its own kongctl namespace, each team's teardown is its own step and
#      only touches that team's resources (dependents first, then the
#      platform team's shared pieces):
#
#        team-b         consumers, consumer groups, credentials, shared model
#        team-a         models, policies, MCP server
#        platform-team  providers, auth strategy, global metrics policy
#
#      kongctl computes the correct dependency order inside each step itself.
#      https://developer.konghq.com/kongctl/ (declarative.md, "delete":
#      "removes the resources selected by the supplied declarative
#      configuration")
#
#      kongctl is state-free - it always queries live Konnect state to build
#      its plan, so pointing this at a file whose resources were never
#      applied (e.g. you skipped a use case) is a no-op for that file, not
#      an error.
#
#      Nothing here uses --auto-approve: kongctl shows you each delete plan and
#      asks for confirmation before touching anything, so you approve each
#      namespace separately.
#
#      The platform team's resources are `protected: true`
#      (platform/00-platform.yaml), so kongctl will not delete them while that
#      is set. Phase 2 removes them along with the whole control plane. To
#      delete them individually first, set `protected: false` in
#      platform/00-platform.yaml and platform/05-observability.yaml, run
#      `kongctl apply` on both, then re-run this script.
#
#   2) The quickstart installer's own teardown (-d) - destroys the Konnect
#      control plane AND the local Docker data plane it provisioned. This
#      alone is a superset of step 1 (it deletes the whole control plane,
#      AI Gateway included - and with it every child in every namespace), so
#      step 1 is defense-in-depth / an explicit accounting of what's being
#      removed, not strictly required for a clean end state.
#
# Run this when you're done demoing. Needs the namespace variables from
# 00-setup.sh only for the on-screen summary; the YAML files read them via !env,
# so `source 00-setup.sh` first.
set -euo pipefail
: "${KONNECT_TOKEN:?}"
: "${PLATFORM_NS:?source 00-setup.sh first}"; : "${TEAM_A_NS:?}"; : "${TEAM_B_NS:?}"

cd "$(dirname "$0")"

if [ -z "${AI_GATEWAY_ID:-}" ]; then
  echo "AI_GATEWAY_ID is not set - skipping step 1 (kongctl delete)."
  echo "(This is expected if you never ran the quickstart script this session,"
  echo " or the control plane is already gone.)"
else
  echo "=== 1a) kongctl delete: team-b namespace ($TEAM_B_NS) ==="
  echo "(You'll be shown a plan and asked to confirm before anything is deleted.)"
  kongctl delete \
    -f team-b/08-consumer-groups.yaml \
    -f team-b/07-consumer-rate-limits.yaml \
    --pat "$KONNECT_TOKEN"
  echo
  echo "Note: team-b/08-add-group-membership.sh's PUT to gamma-llc's consumer-groups"
  echo "isn't tracked by kongctl (it's a direct API call, not declarative"
  echo "config) - but deleting the gamma-llc consumer above removes its group"
  echo "membership too, so there's nothing extra to clean up for that."
  echo

  echo "=== 1b) kongctl delete: team-a namespace ($TEAM_A_NS) ==="
  kongctl delete \
    -f team-a/06-mcp-server.yaml \
    -f team-a/04-guardrails.yaml \
    -f team-a/03-token-cost-mgmt.yaml \
    -f team-a/02-failover.yaml \
    -f team-a/01-multi-model-routing.yaml \
    --pat "$KONNECT_TOKEN"
  echo

  echo "=== 1c) kongctl delete: platform namespace ($PLATFORM_NS) - protected ==="
  echo "(These resources are protected: true, so kongctl is expected to refuse."
  echo " Step 2 removes them with the control plane. See the notes at the top of"
  echo " this script to unprotect and delete them individually instead.)"
  kongctl delete \
    -f platform/05-observability.yaml \
    -f platform/00-platform.yaml \
    --pat "$KONNECT_TOKEN" || echo "(platform delete did not complete - continuing to step 2)"
fi

echo
echo "=== 2) Tearing down the Konnect control plane + local Docker data plane ==="
echo "(This removes the entire control plane, including every namespace's resources.)"
read -r -p "Proceed with full teardown? [y/N] " ANSWER
case "$ANSWER" in
  y|Y|yes|YES) curl -Ls https://get.konghq.com/ai | bash -s -- -d ;;
  *) echo "Skipped. Re-run this script when you're ready." ;;
esac
