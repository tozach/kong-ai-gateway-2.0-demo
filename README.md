# Kong AI Gateway 2.0 demo kit

A runnable demo of six AI Gateway 2.0 capabilities, built on Konnect + a local
Docker data plane (the standard hybrid topology). Every YAML file uses real
AI Gateway 2.0 entities (`ai_gateway_model_providers`, `ai_gateway_models`,
`ai_gateway_policies`, `ai_gateway_mcp_servers`) applied with `kongctl`.

## What's covered

1. **Multi-model routing** - one endpoint, provider picked by the `model` field.
2. **Failover** - automatic retry across providers when the primary fails.
3. **Token / cost management** - per-request cost tracking + token-based rate limiting.
4. **AI Guardrails** - block prompts matching deny patterns before they reach the LLM.
5. **AI Observability** - token/cost/latency analytics, built in.
6. **Expose an API as MCP** - wrap a REST API as an MCP tool.
7. **Per-consumer rate limiting** - different token budgets for different callers of the same model.
8. **AI Consumer Groups** - one shared policy attachment for many consumers, instead of one per consumer.

## Prerequisites

- A Konnect account and a [Personal Access Token](https://cloud.konghq.com/global/account/tokens).
- [kongctl](https://developer.konghq.com/kongctl/) v1.15.1+ (`kongctl version` to check).
- Docker, for the local data plane the quickstart script provisions.
- An OpenAI API key.
- An Anthropic API key (default second provider used below) **or** a Gemini
  API key (see [Using Gemini instead](#using-gemini-instead-of-anthropic)).

## Setup

1. **Fill in credentials.** Open `00-setup.sh`, fill in your keys and update the `AI_GATEWAY_ID`, `KONNECT_CONTROL_PLANE_NAME`, `KONNECT_CONTROL_PLANE_URL`,
   and `KONNECT_PROXY_URL` based on your Kong install, then:
   ```sh
   source 00-setup.sh
   ```
2. **Apply the demo configs in order** (each depends on the AI Model Providers
   created in step 1, except MCP which is independent):
   ```sh
   kongctl apply -f 01-multi-model-routing.yaml --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 02-failover.yaml            --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 03-token-cost-mgmt.yaml      --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 04-guardrails.yaml           --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 05-observability.yaml        --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 06-mcp-server.yaml           --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 07-consumer-rate-limits.yaml --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f 08-consumer-groups.yaml      --auto-approve --pat "$KONNECT_TOKEN"
   ./08-add-group-membership.sh
   ```

## Running the demo

Run each numbered test script in order, in front of your audience. Every
script prints a one-line "talk track" at the end explaining what to point at.

```sh
./01-test-multi-model.sh
./02-test-failover.sh
./03-test-cost-mgmt.sh
./04-test-guardrails.sh
./05-test-observability.sh
./06-test-mcp.sh
./07-test-consumer-rate-limits.sh
./08-test-consumer-groups.sh
```

### 1. Multi-model routing

`01-multi-model-routing.yaml` creates two AI Models sharing the same route
(`/v1`), disambiguated by the `model` field in the request body:
`gpt-4o-demo` -> OpenAI, `claude-demo` -> Anthropic. Same URL, same
OpenAI-compatible request/response shape, both providers.

### 2. Failover

`02-failover.yaml` creates a third AI Model (`resilient-chat`) with two
targets across both providers, using the `priority` load-balancing algorithm
(`config.balancer.algorithm: priority`). The higher-weight target (OpenAI,
weight 100) gets all traffic until it fails per `failover_criteria`; only
then does traffic move to the lower-weight target (Anthropic, weight 10).

`02-test-failover.sh` demonstrates this live: it deliberately swaps in a
broken OpenAI credential, re-applies, shows the *same* request now answered
by Anthropic, then restores the real key.

### 3. Token / cost management

`03-token-cost-mgmt.yaml` attaches an `ai-rate-limiting-advanced` policy
(100 total tokens per 60s - deliberately tight for a live demo) and sets
`input_cost` / `output_cost` on the target so AI Gateway calculates real
dollar cost per request. `03-test-cost-mgmt.sh` fires a few requests until
you see the `429` and the `X-AI-RateLimit-*` headers.

> Cost accounting is reflected on the *next* request after the one that
> incurred it - this is a documented AI Gateway behavior, not a bug in the
> script.

### 4. AI Guardrails

`04-guardrails.yaml` attaches an `ai-prompt-guard` policy with deny patterns
(a fake "ignore all instructions" jailbreak attempt, and a PII-fishing
phrase). `04-test-guardrails.sh` shows one blocked (`400`) and one clean
(`200`) request - the blocked one never reaches OpenAI, so there's no
upstream cost or PII exposure.

### 5. AI Observability

No extra config needed for the headline demo: AI Gateway automatically
records tokens, cost, and latency for every AI Model and streams it to
Konnect. After running use cases 1-4, open **Konnect > AI Gateway > your
gateway > Analytics/Explorer** and show the breakdown by provider and model.

`05-observability.yaml` optionally adds a global Prometheus policy
(`config.ai_metrics: true`) if you want to pipe metrics into your own stack -
this needs the data plane's Status API enabled separately and isn't required
for the Konnect-native demo.

### 6. Expose an API as MCP

`06-mcp-server.yaml` wraps the free, keyless [Open-Meteo](https://open-meteo.com)
weather API as an MCP tool (`get-current-weather`), so any MCP client can call
it without knowing (or caring) that it's backed by a REST API.
`06-test-mcp.sh` runs the full MCP handshake (`initialize` ->
`notifications/initialized` -> `tools/list` -> `tools/call`).

### 7. Per-consumer rate limiting

`07-consumer-rate-limits.yaml` reuses the existing AI Gateway and
`openai-provider` (from `01-multi-model-routing.yaml`) and adds:

- An `ai_gateway_auth_strategies` entry (`consumer-key-auth`, `key-auth` type)
  so AI Gateway can identify which caller is making each request via an
  `apikey` header. An Auth Strategy only takes effect once it's referenced
  from a Model's `access.auth_strategies` - `consumer-demo-model` does that.
- Two `ai-rate-limiting-advanced` policies with different token budgets:
  `consumer-limit-gold` (100,000 tokens/hour) and `consumer-limit-standard`
  (20,000 tokens/hour).
- Two `ai_gateway_consumers` - `acme-corp` (gold) and `beta-inc` (standard) -
  each with its **own** policy attached directly via its `policies` field. AI
  Gateway applies whichever policies are attached to the identified caller,
  so the two consumers' token budgets are tracked completely independently
  even though they call the exact same route and model.
- `ai_gateway_consumer_credentials` for each consumer, with the `api_key`
  value supplied via `!secret` (rather than letting Konnect auto-generate one)
  purely so the test script has a known key to send - `ACME_CORP_API_KEY` /
  `BETA_INC_API_KEY` in `00-setup.sh` (these are demo bearer tokens, not real
  provider secrets).

`07-test-consumer-rate-limits.sh` calls the shared `/v1-consumers` route as
both consumers and shows each one's own `X-AI-RateLimit-*` headers moving
independently.

### 8. AI Consumer Groups

`08-consumer-groups.yaml` adds an `ai_gateway_consumer_groups` entry
(`partner-tier`) with a single `ai-rate-limiting-advanced` policy
(`partner-tier-limit`, 50,000 tokens/hour) attached **to the group**, plus a
new consumer (`gamma-llc`) with **no per-consumer policy at all** - its
budget comes entirely from group membership.

> **Group membership has no kongctl declarative field.** Kong's own docs are
> explicit: "Membership isn't a field on either entity's body. Manage it
> through dedicated sub-resource endpoints," and kongctl's declarative
> reference doesn't model it either. So after applying the YAML, run
> `./08-add-group-membership.sh`, which makes one direct Konnect API call
> (`PUT /ai-gateways/{gatewayId}/consumers/gamma-llc/consumer-groups`) to add
> `gamma-llc` to `partner-tier`. Everything else in this use case is still
> ordinary declarative `kongctl apply`.

`08-test-consumer-groups.sh` calls the same `/v1-consumers` route as `gamma-llc`
and shows its `X-AI-RateLimit-*` headers - proof its budget is live even
though it has zero policies of its own.

## Using Gemini instead of Anthropic

If you'd rather use Gemini as the second provider:

1. In `01-multi-model-routing.yaml`, replace the `anthropic-provider` block with:
   ```yaml
   - ref: gemini-provider
     ai_gateway: !lookup {id: !env AI_GATEWAY_ID}
     name: gemini-provider
     display_name: "Gemini"
     type: gemini
     config:
       auth:
         type: basic
         headers:
           - name: x-goog-api-key
             value: !secret {source: !env GEMINI_API_KEY}
   ```
2. In every `targets` block that currently says `provider: anthropic-provider`
   / `config: {type: anthropic}` (files `01`, `02`), change to
   `provider: gemini-provider` / `config: {type: gemini}`, and swap the
   target `name` to a Gemini model, e.g. `gemini-2.5-flash`.
3. Export `GEMINI_API_KEY` instead of `ANTHROPIC_API_KEY` in `00-setup.sh`.

## Troubleshooting

**`Error: ... unsupported YAML tag: !secret`** - your installed `kongctl`
predates the `!secret` tag. Upgrade kongctl (`kongctl version` to check,
then reinstall the latest from [developer.konghq.com/kongctl](https://developer.konghq.com/kongctl/) -
v1.15.1+ is required). If you can't upgrade right away, swap
`value: !secret {source: !env NAME}` for plain `value: !env NAME` on the two
provider credential fields in `01-multi-model-routing.yaml` - it's deprecated
but still accepted, and kongctl will warn on every apply until you move back
to `!secret`.

**`kongctl apply` says "No changes detected" but a provider's credential is
still wrong** (e.g. you edited it in the Konnect UI, or it was set to a
broken/placeholder value at some point) - `config.auth.headers[].value` on an
AI Model Provider is a *write-only* field: the Konnect API never returns it,
so kongctl can't diff it against remote state and silently leaves whatever
value is already live in place - "No changes detected" does **not** mean the
credential is correct, only that nothing *else* changed. Force the write:
```sh
kongctl apply -f 01-multi-model-routing.yaml --auto-approve --pat "$KONNECT_TOKEN" \
  --write-secret openai-provider#config.auth.headers[].value
```
Or just run `./fix-provider-credentials.sh`, which re-writes both the OpenAI
and Anthropic provider credentials from your current `$OPENAI_AUTH_HEADER` /
`$ANTHROPIC_API_KEY` env vars in one shot. `02-test-failover.sh` no longer
needs this - it forces a 404 by renaming the target model instead of
touching credentials (see the next item).

**Failover demo doesn't fail over when you break the API key** - AI
Gateway's `failover_criteria` allowed values are `error, http_403, http_404,
http_429, http_500, http_502, http_503, http_504, invalid_header,
non_idempotent, timeout` - **`http_401` is not one of them**. A bad/missing
credential is treated as a client/config problem, not a transient upstream
fault, so AI Gateway deliberately will not fail over on it. `02-test-failover.sh`
instead forces a 404 by temporarily pointing the OpenAI target at a
nonexistent model name - never touch the API key to demo failover.

**Failover demo still doesn't fail over even on the 404** - this mirrors
nginx's `proxy_next_upstream`: by default, a POST request is never retried
against the next target on a business-level error status, even one listed in
`failover_criteria` - only on transport failures (`error`, `timeout`). Since
every chat completion is a POST, `non_idempotent` must also be in
`failover_criteria` or the 404/429/5xx just gets returned to the client
as-is. Both `02-failover.yaml` and `02-test-failover.sh` already include it.

**Failover test request still returns OpenAI's answer right after "breaking"
the target** - the local Docker data plane pulls config from Konnect
asynchronously; `kongctl apply` reporting success at the control-plane level
doesn't mean the data plane has it yet. `02-test-failover.sh` polls for up to
~30s for this reason - if you're testing manually, wait a few seconds after
`kongctl apply` before curling.

**`echo $KONNECT_TOKEN` prints nothing after running `00-setup.sh`** - you
executed it (`./00-setup.sh`); `export`s from an executed script don't reach
your shell. Use `source ./00-setup.sh` (or `. ./00-setup.sh`) instead.

**`kongctl get ai-gateway consumer-groups ...` says unknown command** - the
exact subcommand names under `kongctl get ai-gateway` can vary by version;
run `kongctl get ai-gateway --help` to see what's actually available (this is
the same issue hit earlier with `policies`/`models` in use cases 3-4).

## Cleanup

```sh
./cleanup.sh
```

Two phases:
 
1. `kongctl delete`, pointed at all eight `*.yaml` files, removes every AI
   Gateway object this kit created - model providers, models, policies, auth
   strategies, consumers, consumer credentials, and the consumer group -
   individually, in the correct dependency order (kongctl works this out
   itself). You'll see a plan and a confirmation prompt before anything is
   deleted (this step deliberately does **not** use `--auto-approve`).
2. The quickstart installer's own teardown (`-d`), which destroys the whole
   Konnect control plane and local Docker data plane - a superset of step 1.
Step 1 is skipped automatically if `AI_GATEWAY_ID` isn't set (e.g. you're
cleaning up in a fresh shell that never ran the quickstart script this
session).