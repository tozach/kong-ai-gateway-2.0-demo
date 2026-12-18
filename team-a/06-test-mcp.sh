#!/usr/bin/env bash
# Use case 6: Expose an API as MCP - test script
# Follows the MCP Streamable HTTP handshake: initialize -> notifications/initialized -> tools/list -> tools/call
set -euo pipefail
: "${KONNECT_PROXY_URL:?}"

echo "=== 1) Initialize session ==="
INIT_RESPONSE=$(curl -si -X POST "$KONNECT_PROXY_URL/weather-mcp/" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  --json '{
    "jsonrpc": "2.0",
    "id": 1,
    "method": "initialize",
    "params": {
      "protocolVersion": "2025-06-18",
      "capabilities": {},
      "clientInfo": {"name": "weather-mcp-test", "version": "1.0.0"}
    }
  }')
echo "$INIT_RESPONSE"

SESSION_ID=$(echo "$INIT_RESPONSE" | grep -i '^Mcp-Session-Id:' | awk '{print $2}' | tr -d '\r')
echo "Session ID: $SESSION_ID"
echo

echo "=== 2) Complete handshake with notifications/initialized ==="
curl -si -X POST "$KONNECT_PROXY_URL/weather-mcp/" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -H "Mcp-Session-Id: $SESSION_ID" \
  --json '{"jsonrpc": "2.0", "method": "notifications/initialized"}'
echo -e "\n"

echo "=== 3) List available tools ==="
curl -s -X POST "$KONNECT_PROXY_URL/weather-mcp/" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -H "Mcp-Session-Id: $SESSION_ID" \
  --json '{"jsonrpc": "2.0", "id": 2, "method": "tools/list"}'
echo -e "\n"

echo "=== 4) Call get-current-weather for Berlin (52.52, 13.41) ==="
curl -s -X POST "$KONNECT_PROXY_URL/weather-mcp/" \
  --no-progress-meter --fail-with-body \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -H "Mcp-Session-Id: $SESSION_ID" \
  --json '{
    "jsonrpc": "2.0",
    "id": 3,
    "method": "tools/call",
    "params": {
      "name": "get-current-weather",
      "arguments": {"query_latitude": 52.52, "query_longitude": 13.41}
    }
  }'
echo -e "\n"

echo "Observation: this REST API was never designed for agents. Kong exposed it as an"
echo "MCP tool with zero code changes to the upstream API, and any MCP client can now call it."
