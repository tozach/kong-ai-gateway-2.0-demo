#!/usr/bin/env bash
# Use case 1: Multi-model routing - test script
set -euo pipefail
: "${KONNECT_PROXY_URL:?Export KONNECT_PROXY_URL first (from the quickstart script output)}"

echo "=== Calling gpt-4o-demo (routes to OpenAI) ==="
curl -s -X POST "$KONNECT_PROXY_URL/v1/chat/completions" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" \
  --json '{
    "model": "gpt-4o-demo",
    "messages": [{"role": "user", "content": "In one short sentence, which model are you?"}]
  }'
echo -e "\n"

echo "=== Calling claude-demo (routes to Anthropic) - SAME endpoint, SAME shape ==="
curl -s -X POST "$KONNECT_PROXY_URL/v1/chat/completions" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" \
  --json '{
    "model": "claude-demo",
    "messages": [{"role": "user", "content": "In one short sentence, which model are you?"}]
  }'
echo -e "\n"

echo "Observation: same URL, same request/response shape (OpenAI-compatible), only the"
echo "\"model\" field changed. The client never touches provider-specific auth or SDKs."