#!/usr/bin/env bash
# Use case 5: AI Observability - test script
#
# There's nothing to "trip" here - just generate a bit more traffic (reusing
# earlier use cases) so the Konnect Analytics dashboard has something to show.
set -euo pipefail
: "${KONNECT_PROXY_URL:?}"

echo "Generating a little more traffic across providers for the dashboard..."
for m in gpt-4o-demo claude-demo; do
  curl -s -o /dev/null -w "model=$m status=%{http_code}\n" \
    -X POST "$KONNECT_PROXY_URL/v1/chat/completions" \
    -H "Content-Type: application/json" \
    --json "{\"model\":\"$m\",\"messages\":[{\"role\":\"user\",\"content\":\"Give me a random fun fact.\"}]}"
done

cat <<'EOF'

Now open, in Konnect:
  AI Gateway > <your gateway> > Analytics (or Explorer)

Show:
  - Requests / tokens / cost broken out by AI Model and provider (OpenAI vs Anthropic)
  - Latency per provider (useful to justify the lowest-latency / priority
    load-balancing choices from use case 2)
  - Everything above was recorded automatically - no logging code, no extra
    plugin config required for this baseline view.
EOF
