#!/usr/bin/env bash
# Tears down the demo in two phases:
#
#   1) kongctl delete - removes every AI Gateway object this kit created
#      (policies, models, model providers, auth strategies, consumers,
#      consumer credentials, consumer groups, MCP server) via kongctl's
#      declarative "delete" command, pointed at the SAME YAML files used to
#      create them. kongctl computes the correct dependency order itself
#      (e.g. a model referencing a provider gets deleted before the
#      provider) - you don't need to sequence this by hand.
#      https://developer.konghq.com/kongctl/ (declarative.md, "delete":
#      "removes the resources selected by the supplied declarative
#      configuration")
#
#      kongctl is state-free - it always queries live Konnect state to build
#      its plan, so pointing this at a file whose resources were never
#      applied (e.g. you skipped a use case) is a no-op for that file, not
#      an error.
#
#      This does NOT use --auto-approve, so kongctl will show you the delete
#      plan and prompt for confirmation before touching anything.
#
#   2) The quickstart installer's own teardown (-d) - destroys the Konnect
#      control plane AND the local Docker data plane it provisioned. This
#      alone is a superset of step 1 (it deletes the whole control plane,
#      AI Gateway included), so step 1 is defense-in-depth / an explicit
#      accounting of what's being removed, not strictly required for a
#      clean end state.
#
# Run this when you're done demoing.
set -euo pipefail
: "${KONNECT_TOKEN:?}"

if [ -z "${AI_GATEWAY_ID:-}" ]; then
  echo "AI_GATEWAY_ID is not set - skipping step 1 (kongctl delete)."
  echo "(This is expected if you never ran the quickstart script this session,"
  echo " or the control plane is already gone.)"
else
  echo "=== 1) kongctl delete: removing all AI Gateway objects this kit created ==="
  echo "(You'll be shown a plan and asked to confirm before anything is deleted.)"
  kongctl delete \
    -f 08-consumer-groups.yaml \
    -f 07-consumer-rate-limits.yaml \
    -f 06-mcp-server.yaml \
    -f 05-observability.yaml \
    -f 04-guardrails.yaml \
    -f 03-token-cost-mgmt.yaml \
    -f 02-failover.yaml \
    -f 01-multi-model-routing.yaml \
    --pat "$KONNECT_TOKEN"
  echo
  echo "Note: 08-add-group-membership.sh's PUT to gamma-llc's consumer-groups"
  echo "isn't tracked by kongctl (it's a direct API call, not declarative"
  echo "config) - but deleting the gamma-llc consumer above removes its group"
  echo "membership too, so there's nothing extra to clean up for that."
fi

echo
echo "=== 2) Tearing down the Konnect control plane + local Docker data plane ==="
curl -Ls https://get.konghq.com/ai | bash -s -- -d