#!/usr/bin/env bash
# Use case 8: AI Consumer Groups - test script
#
# gamma-llc has NO per-consumer policy (unlike acme-corp/beta-inc in use case
# 7) - its 50,000 tokens/hour budget comes entirely from partner-tier group
# membership. Calls the SAME /v1-consumers route from use case 7.
set -euo pipefail
: "${KONNECT_PROXY_URL:?}"; : "${GAMMA_LLC_API_KEY:?}"

REQ='{"model":"consumer-demo-model","messages":[{"role":"user","content":"Say hello in five words."}]}'

echo "=== Polling until the config + group membership has propagated (up to ~30s) ==="
STATUS=""
for i in $(seq 1 15); do
  STATUS=$(curl -s -o /tmp/gamma-body.json -w "%{http_code}" \
    -X POST "$KONNECT_PROXY_URL/v1-consumers/chat/completions" \
    -H "Content-Type: application/json" -H "apikey: $GAMMA_LLC_API_KEY" \
    --json "$REQ" || true)
  if [ "$STATUS" = "200" ]; then
    echo "(live after ~$((i * 2))s)"
    break
  fi
  sleep 2
done
echo "HTTP $STATUS"
if [ "$STATUS" != "200" ]; then
  echo "Still not 200 after ~30s. Checklist:"
  echo "  1) Did you run ./team-b/08-add-group-membership.sh after applying 08-consumer-groups.yaml?"
  echo "  2) kongctl get ai-gateway consumers --gateway-id \$AI_GATEWAY_ID --pat \"\$KONNECT_TOKEN\""
  exit 0
fi

echo -e "\n=== Gamma LLC call - watch X-AI-RateLimit-* (scoped by partner-tier policy) ==="
curl -s -D /tmp/gamma-headers.txt -o /tmp/gamma-body.json \
  -X POST "$KONNECT_PROXY_URL/v1-consumers/chat/completions" \
  -H "Content-Type: application/json" -H "apikey: $GAMMA_LLC_API_KEY" \
  --json "$REQ"
grep -i "^x-ai-ratelimit" /tmp/gamma-headers.txt || echo "(no X-AI-RateLimit-* headers - check the group's policy attached correctly)"

echo -e "\nObservation: gamma-llc has zero policies attached directly - its entire 50,000"
echo "tokens/hour budget comes from partner-tier group membership. Add a tenth consumer"
echo "to that group tomorrow and it inherits the same budget with ZERO new policy config -"
echo "that's the difference between one group-level attachment and one per consumer."