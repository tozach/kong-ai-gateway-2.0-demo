#!/usr/bin/env bash
# Kong AI Gateway 2.0 demo - credentials
#
# Usage: `source 00-setup.sh` (do NOT execute with ./00-setup.sh - it needs to
# export vars into your current shell, not a subshell).
#
# Fill these in before sourcing.

export KONNECT_TOKEN='kpat_xxx'

export OPENAI_API_KEY='sk-proj-xxxx'
export OPENAI_AUTH_HEADER="Bearer $OPENAI_API_KEY"

# --- Second provider: Anthropic is the default used in these demo configs ---
export ANTHROPIC_API_KEY='sk-ant-api03-xxx'

export AI_GATEWAY_ID='xxx'
export KONNECT_CONTROL_PLANE_NAME='demo-ai-gw20'
export KONNECT_CONTROL_PLANE_URL='https://us.api.konghq.com'
export KONNECT_PROXY_URL='http://localhost:8000'
# --- Alternative: Gemini instead of Anthropic -------------------------------
# If you'd rather demo with Gemini, uncomment the line below and see the
# "Using Gemini instead of Anthropic" section in README.md for the small
# edits needed in the *.yaml files (provider type/auth header + model name).
# export GEMINI_API_KEY='YOUR_GEMINI_API_KEY'

# --- Use case 7: per-consumer rate limiting ----------------------------------
# These are NOT provider secrets - just demo bearer tokens the test script
# sends as the "apikey" header to identify each AI Consumer. Any string works.
export ACME_CORP_API_KEY='demo-acme-corp-key-12345'
export BETA_INC_API_KEY='demo-beta-inc-key-67890'

# --- Use case 8: AI Consumer Groups ------------------------------------------
export GAMMA_LLC_API_KEY='demo-gamma-llc-key-24680'

echo "Credentials exported. Next steps:"
echo "  1) Run the AI Gateway quickstart script (see README.md step 2)."
echo "  2) Copy/export the AI_GATEWAY_ID, KONNECT_PROXY_URL, etc. it prints."
echo "  3) Re-source this file if your shell was reset."
echo "  4) Apply configs in order: 01-*.yaml, 02-*.yaml, ... 06-*.yaml"