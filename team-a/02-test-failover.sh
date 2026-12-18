#!/usr/bin/env bash
# Use case 2: Failover - test script
#
# Live demo trick: we deliberately point the OpenAI target at a model name
# that doesn't exist (forcing a 404 from OpenAI), re-apply, and show the SAME
# request now succeeding via Anthropic instead - then restore the real model
# name. We do NOT break the API key for this: failover_criteria's allowed
# values do not include http_401, so AI Gateway will not fail over on an auth
# failure (see the note in team-a/02-failover.yaml) - only on 404/429/5xx/timeout/etc.
set -euo pipefail
: "${KONNECT_PROXY_URL:?}"; : "${KONNECT_TOKEN:?}"; : "${AI_GATEWAY_ID:?}"; : "${TEAM_A_NS:?source 00-setup.sh first}"

REQ='{"model":"resilient-chat","messages":[{"role":"user","content":"Say this is a test!"}]}'

echo "=== 1) Normal request - should succeed via OpenAI (weight 100, tried first) ==="
curl -s -X POST "$KONNECT_PROXY_URL/v1-resilient/chat/completions" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" --json "$REQ" | tee /tmp/failover-before.json
echo -e "\n"

echo "=== 2) Pointing the OpenAI target at a nonexistent model (forces a 404)... ==="
kongctl apply -f - --auto-approve --pat "$KONNECT_TOKEN" <<EOF
_defaults:
  kongctl:
    namespace: !env TEAM_A_NS

ai_gateway_models:
  - ref: resilient-chat
    ai_gateway: !lookup {id: !env AI_GATEWAY_ID}
    name: resilient-chat
    display_name: "Resilient Chat (OpenAI -> Anthropic failover)"
    type: model
    capabilities:
      - generate
    formats:
      - type: openai
    targets:
      - name: gpt-4o-nonexistent-failover-demo
        provider: openai-provider
        weight: 100
        config:
          type: openai
      - name: claude-sonnet-5
        provider: anthropic-provider
        weight: 10
        config:
          type: anthropic
          max_tokens: 1024
    policies: []
    config:
      route:
        paths:
          - /v1-resilient
        model:
          body_param: model
          values:
            - resilient-chat
      balancer:
        algorithm: priority
        retries: 3
        failover_criteria:
          - error
          - timeout
          - http_404
          - http_429
          - http_500
          - http_502
          - http_503
          - non_idempotent
        max_fails: 1
        fail_timeout: 30000
EOF

echo "=== 3) Same request again - AI Gateway should now fail over to Anthropic ==="
echo "(polling for up to ~30s - the local data plane needs a moment to pull the new config"
echo " from Konnect after 'kongctl apply' reports success at the control-plane level)"
RESPONSE=""
for i in $(seq 1 15); do
  RESPONSE=$(curl -s -X POST "$KONNECT_PROXY_URL/v1-resilient/chat/completions" \
    -H "Content-Type: application/json" --json "$REQ" || true)
  if echo "$RESPONSE" | grep -qi "claude"; then
    echo "(config propagated after ~$((i * 2))s)"
    break
  fi
  sleep 2
done
echo "$RESPONSE" | tee /tmp/failover-after.json
if ! echo "$RESPONSE" | grep -qi "claude"; then
  echo -e "\nStill seeing OpenAI/gpt-4o after ~30s - config may need more time to propagate," \
       "or the data plane hasn't reconnected. Re-run this script, or check with:" \
       "  curl -s -X POST \"\$KONNECT_PROXY_URL/v1-resilient/chat/completions\" -H \"Content-Type: application/json\" --json '$REQ'"
fi
echo -e "\n"

echo "=== 4) Restoring the real OpenAI target (gpt-4o) ==="
kongctl apply -f team-a/02-failover.yaml --auto-approve --pat "$KONNECT_TOKEN"

echo
echo "Observation: compare /tmp/failover-before.json and /tmp/failover-after.json -"
echo "same client request both times, different provider answered. Zero client-side retry code."
echo "Note: we forced a 404 (unknown model), not a broken API key - AI Gateway does NOT fail over"
echo "on 401s by design (see 02-failover.yaml). It also needs 'non_idempotent' in failover_criteria"
echo "to retry a POST at all (nginx-style semantics) - without it, even a listed status like 404"
echo "would just be returned to the client instead of triggering failover."