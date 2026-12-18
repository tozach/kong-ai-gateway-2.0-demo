#!/usr/bin/env bash
# Use case 3: Token / cost management - test script
set -euo pipefail
: "${KONNECT_PROXY_URL:?}"

REQ='{"model":"cost-demo-model","messages":[{"role":"user","content":"Write one sentence about the ocean."}]}'

for i in 1 2 3 4; do
  echo "=== Request #$i ==="
  curl -s -o /tmp/cost-resp.json -D /tmp/cost-headers.txt -w "HTTP %{http_code}\n" \
    -X POST "$KONNECT_PROXY_URL/v1-cost/chat/completions" \
    -H "Content-Type: application/json" --json "$REQ"
  echo "--- Rate limit headers ---"
  grep -i "X-AI-RateLimit" /tmp/cost-headers.txt || echo "(none yet)"
  echo "--- Body ---"
  cat /tmp/cost-resp.json
  echo -e "\n"
  sleep 1
done

echo "Observation: watch the X-AI-RateLimit-Remaining-* header count down across requests,"
echo "then the 429 + {\"message\": \"API rate limit exceeded...\"} once the 100-token/60s budget is used."
echo "Cost per request (using the input_cost/output_cost set on the target) shows up in"
echo "Konnect > AI Gateway > Analytics without any extra code."