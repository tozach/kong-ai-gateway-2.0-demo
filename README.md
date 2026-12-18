# Kong AI Gateway 2.0 demo kit

A runnable demo of nine AI Gateway 2.0 capabilities, built on Konnect + a local
Docker data plane (the standard hybrid topology). Every YAML file uses real
AI Gateway 2.0 entities (`ai_gateway_model_providers`, `ai_gateway_models`,
`ai_gateway_policies`, `ai_gateway_mcp_servers`) applied with `kongctl`.

The kit is organised the way a real organisation would run it: **one shared AI
Gateway, three owners, three kongctl namespaces** (see
[Repository layout](#repository-layout) and
[9. Namespaces and federated management](#9-namespaces-and-federated-management)).

## What's covered

1. **Multi-model routing** - one endpoint, provider picked by the `model` field.
2. **Failover** - automatic retry across providers when the primary fails.
3. **Token / cost management** - per-request cost tracking + token-based rate limiting.
4. **AI Guardrails** - block prompts matching deny patterns before they reach the LLM.
5. **AI Observability** - token/cost/latency analytics, built in.
6. **Expose an API as MCP** - wrap a REST API as an MCP tool.
7. **Per-consumer rate limiting** - different token budgets for different callers of the same model.
8. **AI Consumer Groups** - one shared policy attachment for many consumers, instead of one per consumer.
9. **Namespaces and federated management** - platform and app teams manage one shared AI Gateway from separate kongctl namespaces, with guardrails that stop one team's config from touching another's.

## Repository layout

```
00-setup.sh                      credentials + namespace variables (source it)
cleanup.sh                       per-namespace teardown, with confirmations
platform/                        namespace $PLATFORM_NS  (default: platform-team)
  00-platform.yaml                 providers + key-auth strategy (protected)
  05-observability.yaml            global Prometheus AI metrics policy (protected)
team-a/                          namespace $TEAM_A_NS    (default: team-a)
  01-multi-model-routing.yaml      02-failover.yaml      03-token-cost-mgmt.yaml
  04-guardrails.yaml               06-mcp-server.yaml    + matching NN-test-*.sh
team-b/                          namespace $TEAM_B_NS    (default: team-b)
  07-consumer-rate-limits.yaml     08-consumer-groups.yaml
  08-add-group-membership.sh       + matching NN-test-*.sh
federated/                       use case 9 (plan-only, never applies anything)
```

The split follows who would own each piece in practice: the platform team holds
the shared provider credentials, the auth strategy and gateway-wide metrics;
team-a builds AI models and policies on top of them; team-b runs the
multi-tenant consumer use cases. Teams refer to the platform team's providers
and auth strategy **by name** (`provider: openai-provider`,
`auth_strategies: [consumer-key-auth]`) and never declare them.

## Prerequisites

- A Konnect account and a [Personal Access Token](https://cloud.konghq.com/global/account/tokens).
- [kongctl](https://developer.konghq.com/kongctl/) v1.23.0+ (`kongctl version` to check). v1.23.0 is the release that added federated ownership of AI Gateway children, which the per-team namespaces rely on; `!secret` support needs v1.15.1+.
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
   This also exports the three namespace variables (`PLATFORM_NS`, `TEAM_A_NS`,
   `TEAM_B_NS`, defaulting to `platform-team` / `team-a` / `team-b`). Every YAML
   file reads its namespace from one of them, so **always `source 00-setup.sh`
   in the shell you run `kongctl` from**. To use different names, set them
   before sourcing, e.g. `TEAM_A_NS=acme-a source 00-setup.sh`.
2. **Apply the platform team's config first.** Everything else depends on the
   AI Model Providers and auth strategy it creates:
   ```sh
   kongctl apply -f platform/00-platform.yaml --auto-approve --pat "$KONNECT_TOKEN"
   ```
3. **Apply the app teams' configs in order** (MCP and the metrics policy are independent):
   ```sh
   kongctl apply -f team-a/01-multi-model-routing.yaml --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f team-a/02-failover.yaml            --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f team-a/03-token-cost-mgmt.yaml     --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f team-a/04-guardrails.yaml          --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f platform/05-observability.yaml     --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f team-a/06-mcp-server.yaml          --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f team-b/07-consumer-rate-limits.yaml --auto-approve --pat "$KONNECT_TOKEN"
   kongctl apply -f team-b/08-consumer-groups.yaml     --auto-approve --pat "$KONNECT_TOKEN"
   ./team-b/08-add-group-membership.sh
   ```
   These use `kongctl apply` (create/update only, never delete), so applying
   one file at a time is safe. Don't swap in `kongctl sync` file-by-file - see
   [apply vs sync](#apply-vs-sync-with-namespaces).

## Running the demo

Run each numbered test script in order, in front of your audience. Every
script prints a one-line "talk track" at the end explaining what to point at.

```sh
./team-a/01-test-multi-model.sh
./team-a/02-test-failover.sh
./team-a/03-test-cost-mgmt.sh
./team-a/04-test-guardrails.sh
./platform/05-test-observability.sh
./team-a/06-test-mcp.sh
./team-b/07-test-consumer-rate-limits.sh
./team-b/08-test-consumer-groups.sh
./federated/09-test-federated.sh
```

### 1. Multi-model routing

`team-a/01-multi-model-routing.yaml` creates two AI Models sharing the same route
(`/v1`), disambiguated by the `model` field in the request body:
`gpt-4o-demo` -> OpenAI, `claude-demo` -> Anthropic. Same URL, same
OpenAI-compatible request/response shape, both providers.

### 2. Failover

`team-a/02-failover.yaml` creates a third AI Model (`resilient-chat`) with two
targets across both providers, using the `priority` load-balancing algorithm
(`config.balancer.algorithm: priority`). The higher-weight target (OpenAI,
weight 100) gets all traffic until it fails per `failover_criteria`; only
then does traffic move to the lower-weight target (Anthropic, weight 10).

`team-a/02-test-failover.sh` demonstrates this live: it deliberately swaps in a
broken OpenAI credential, re-applies, shows the *same* request now answered
by Anthropic, then restores the real key.

### 3. Token / cost management

`team-a/03-token-cost-mgmt.yaml` attaches an `ai-rate-limiting-advanced` policy
(100 total tokens per 60s - deliberately tight for a live demo) and sets
`input_cost` / `output_cost` on the target so AI Gateway calculates real
dollar cost per request. `team-a/03-test-cost-mgmt.sh` fires a few requests until
you see the `429` and the `X-AI-RateLimit-*` headers.

> Cost accounting is reflected on the *next* request after the one that
> incurred it - this is a documented AI Gateway behavior, not a bug in the
> script.

### 4. AI Guardrails

`team-a/04-guardrails.yaml` attaches an `ai-prompt-guard` policy with deny patterns
(a fake "ignore all instructions" jailbreak attempt, and a PII-fishing
phrase). `team-a/04-test-guardrails.sh` shows one blocked (`400`) and one clean
(`200`) request - the blocked one never reaches OpenAI, so there's no
upstream cost or PII exposure.

### 5. AI Observability

No extra config needed for the headline demo: AI Gateway automatically
records tokens, cost, and latency for every AI Model and streams it to
Konnect. After running use cases 1-4, open **Konnect > AI Gateway > your
gateway > Analytics/Explorer** and show the breakdown by provider and model.

`platform/05-observability.yaml` optionally adds a global Prometheus policy
(`config.ai_metrics: true`) if you want to pipe metrics into your own stack -
this needs the data plane's Status API enabled separately and isn't required
for the Konnect-native demo.

### 6. Expose an API as MCP

`team-a/06-mcp-server.yaml` wraps the free, keyless [Open-Meteo](https://open-meteo.com)
weather API as an MCP tool (`get-current-weather`), so any MCP client can call
it without knowing (or caring) that it's backed by a REST API.
`team-a/06-test-mcp.sh` runs the full MCP handshake (`initialize` ->
`notifications/initialized` -> `tools/list` -> `tools/call`).

### 7. Per-consumer rate limiting

`team-b/07-consumer-rate-limits.yaml` reuses the existing AI Gateway, the
platform team's `openai-provider` and its `consumer-key-auth` auth strategy
(both from `platform/00-platform.yaml`) and adds:

- A reference to the platform team's `consumer-key-auth` strategy (`key-auth`
  type), so AI Gateway can identify which caller is making each request via an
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

`team-b/07-test-consumer-rate-limits.sh` calls the shared `/v1-consumers` route as
both consumers and shows each one's own `X-AI-RateLimit-*` headers moving
independently.

### 8. AI Consumer Groups

`team-b/08-consumer-groups.yaml` adds an `ai_gateway_consumer_groups` entry
(`partner-tier`) with a single `ai-rate-limiting-advanced` policy
(`partner-tier-limit`, 50,000 tokens/hour) attached **to the group**, plus a
new consumer (`gamma-llc`) with **no per-consumer policy at all** - its
budget comes entirely from group membership.

> **Group membership has no kongctl declarative field.** Kong's own docs are
> explicit: "Membership isn't a field on either entity's body. Manage it
> through dedicated sub-resource endpoints," and kongctl's declarative
> reference doesn't model it either. So after applying the YAML, run
> `./team-b/08-add-group-membership.sh`, which makes one direct Konnect API call
> (`PUT /ai-gateways/{gatewayId}/consumers/gamma-llc/consumer-groups`) to add
> `gamma-llc` to `partner-tier`. Everything else in this use case is still
> ordinary declarative `kongctl apply`.

`team-b/08-test-consumer-groups.sh` calls the same `/v1-consumers` route as `gamma-llc`
and shows its `X-AI-RateLimit-*` headers - proof its budget is live even
though it has zero policies of its own.

### 9. Namespaces and federated management

Everything above runs against **one AI Gateway**, but it is applied from three
independent configurations, each in its own kongctl namespace:

| Namespace (env var) | Owns | Files |
|---|---|---|
| `platform-team` (`PLATFORM_NS`) | model providers (the shared LLM credentials), the key-auth strategy, the global metrics policy - all `protected: true` | `platform/` |
| `team-a` (`TEAM_A_NS`) | models, failover, cost/token policies, guardrails, the MCP server | `team-a/` |
| `team-b` (`TEAM_B_NS`) | consumers, credentials, consumer groups, per-tenant policies, the shared consumer model | `team-b/` |

Each YAML file sets its namespace once, with the file-level default:

```yaml
_defaults:
  kongctl:
    namespace: !env TEAM_A_NS
    # protected: true   # platform/ files only: blocks deletion until removed
```

What a namespace gives you, per the [kongctl ownership
docs](https://developer.konghq.com/kongctl/declarative/ownership/):

- **A reconciliation boundary.** `kongctl sync` plans creates, updates and
  deletes only inside the namespaces your files select. team-a's sync can never
  delete team-b's consumers, even though they share a gateway and even the same
  collection types (both teams own `ai_gateway_policies`).
- **Independent ownership of AI Gateway children.** Providers, models,
  policies, consumers and the rest each carry their own namespace. They inherit
  the file's `_defaults`, not the AI Gateway's own metadata, so a team can manage
  children of the shared gateway without claiming the gateway itself.
- **Guardrails you can enforce in CI.** `--require-namespace=<ns>` fails a plan
  whose files resolve to any other namespace; `--require-any-namespace` fails
  one that declares no namespace at all.
- **Protection.** `protected: true` stops `sync`/`delete` removing a resource
  until protection is deliberately switched off.

`federated/09-test-federated.sh` shows all of this live. **It is plan-only: it
never applies, syncs or deletes anything.** It runs four steps:

1. Each team plans its own full file set in sync mode with
   `--require-namespace` - three independent plans, all "no changes".
2. team-b's files are planned while told to expect team-a's namespace - this
   should be **refused**.
3. `federated/09-team-a-empty-models.yaml` declares team-a has *no* models; the
   sync plan lists only team-a's models for deletion - team-b's
   `consumer-demo-model` on the same gateway is untouched.
4. `federated/09-platform-empty-providers.yaml` tries to sync away the
   protected providers - they should not be deletable.

#### Apply vs sync with namespaces

- `kongctl apply` creates and updates and never deletes. It is what the setup
  steps use, one file at a time.
- `kongctl sync` also deletes anything in the selected namespace that isn't in
  your files, and **scope is decided by which collections you declare**: a file
  that declares `ai_gateway_models` makes that file the full desired set of
  models for the namespace. So when you sync a team, pass **all** of that team's
  files together (several `-f` flags, as `09-test-federated.sh` and
  `cleanup.sh` do), never one file at a time.
- Preview first: `kongctl sync -f ... --dry-run`, or
  `kongctl plan --mode sync ... --output-file plan.json` then
  `kongctl diff --plan plan.json`, then `kongctl sync --plan plan.json`.

Example CI step for team-a (namespace pinned independently of the YAML, so a
wrong `TEAM_A_NS` is caught instead of silently syncing somewhere else):

```sh
kongctl plan --mode sync \
  -f team-a/01-multi-model-routing.yaml -f team-a/02-failover.yaml \
  -f team-a/03-token-cost-mgmt.yaml -f team-a/04-guardrails.yaml \
  -f team-a/06-mcp-server.yaml \
  --require-namespace=team-a --output-file team-a-plan.json --pat "$KONNECT_TOKEN"
kongctl diff --plan team-a-plan.json --pat "$KONNECT_TOKEN"
kongctl sync --plan team-a-plan.json --pat "$KONNECT_TOKEN"
```

#### Adopting an existing gateway or resources

The kit references the quickstart's AI Gateway by ID (`!lookup`) and does not
declare it. Kong's own AI Gateway recipes first **adopt** the gateway into a
namespace so kongctl can manage resources on it; if your kongctl version asks
for that, have the platform team do it once:

```sh
kongctl adopt ai-gateway "$KONNECT_CONTROL_PLANE_NAME" \
  --namespace "$PLATFORM_NS" --pat "$KONNECT_TOKEN"
```

Adopting the gateway does not adopt its children, and an existing child must
belong to the intended namespace before kongctl will manage it - existing
models, providers and so on need their own `kongctl adopt` (with
`--declarative-output` to save the YAML). See the [AI Gateway kongctl
guide](https://developer.konghq.com/ai-gateway/kongctl/).

#### Limits to be aware of

- A namespace is an **ownership boundary for declarative config, not access
  control**. Anyone with a PAT that can write to the gateway can still change
  anything through the API or UI. Use Konnect roles/teams for authorization.
- Deleting the **AI Gateway itself** cascades to every child in every
  namespace. Namespaces don't protect against that.
- Don't share one team namespace across independent sync runs (for example
  two environments both using `team-a`): resources one run omits become
  deletion candidates in the other. Use distinct namespaces such as
  `team-a-dev` / `team-a-prod` (set `TEAM_A_NS` accordingly).
- Namespace values are resolved when the plan is built and stay fixed in saved
  plans.

## Using Gemini instead of Anthropic

If you'd rather use Gemini as the second provider:

1. In `platform/00-platform.yaml`, replace the `anthropic-provider` block with:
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
   / `config: {type: anthropic}` (`team-a/01-multi-model-routing.yaml`, `team-a/02-failover.yaml`, and the
   inline YAML in `team-a/02-test-failover.sh`), change to
   `provider: gemini-provider` / `config: {type: gemini}`, and swap the
   target `name` to a Gemini model, e.g. `gemini-2.5-flash`.
3. Export `GEMINI_API_KEY` instead of `ANTHROPIC_API_KEY` in `00-setup.sh`.

## Troubleshooting

**`Error: ... unsupported YAML tag: !secret`** - your installed `kongctl`
predates the `!secret` tag. Upgrade kongctl (`kongctl version` to check,
then reinstall the latest from [developer.konghq.com/kongctl](https://developer.konghq.com/kongctl/) -
v1.15.1+ is required). If you can't upgrade right away, swap
`value: !secret {source: !env NAME}` for plain `value: !env NAME` on the two
provider credential fields in `platform/00-platform.yaml` - it's deprecated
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
kongctl apply -f platform/00-platform.yaml --auto-approve --pat "$KONNECT_TOKEN" \
  --write-secret openai-provider#config.auth.headers[].value
```
Or just run `./fix-provider-credentials.sh`, which re-writes both the OpenAI
and Anthropic provider credentials from your current `$OPENAI_AUTH_HEADER` /
`$ANTHROPIC_API_KEY` env vars in one shot. `team-a/02-test-failover.sh` no longer
needs this - it forces a 404 by renaming the target model instead of
touching credentials (see the next item).

**Failover demo doesn't fail over when you break the API key** - AI
Gateway's `failover_criteria` allowed values are `error, http_403, http_404,
http_429, http_500, http_502, http_503, http_504, invalid_header,
non_idempotent, timeout` - **`http_401` is not one of them**. A bad/missing
credential is treated as a client/config problem, not a transient upstream
fault, so AI Gateway deliberately will not fail over on it. `team-a/02-test-failover.sh`
instead forces a 404 by temporarily pointing the OpenAI target at a
nonexistent model name - never touch the API key to demo failover.

**Failover demo still doesn't fail over even on the 404** - this mirrors
nginx's `proxy_next_upstream`: by default, a POST request is never retried
against the next target on a business-level error status, even one listed in
`failover_criteria` - only on transport failures (`error`, `timeout`). Since
every chat completion is a POST, `non_idempotent` must also be in
`failover_criteria` or the 404/429/5xx just gets returned to the client
as-is. Both `team-a/02-failover.yaml` and `team-a/02-test-failover.sh` already include it.

**Failover test request still returns OpenAI's answer right after "breaking"
the target** - the local Docker data plane pulls config from Konnect
asynchronously; `kongctl apply` reporting success at the control-plane level
doesn't mean the data plane has it yet. `team-a/02-test-failover.sh` polls for up to
~30s for this reason - if you're testing manually, wait a few seconds after
`kongctl apply` before curling.

**`echo $KONNECT_TOKEN` prints nothing after running `00-setup.sh`** - you
executed it (`./00-setup.sh`); `export`s from an executed script don't reach
your shell. Use `source ./00-setup.sh` (or `. ./00-setup.sh`) instead.

**`Error: ... namespace ...` or an empty namespace on apply/plan** - the YAML
files read their namespace from `PLATFORM_NS`, `TEAM_A_NS` or `TEAM_B_NS` via
`!env`; if you didn't `source 00-setup.sh` in this shell, the variable is empty
and kongctl rejects the file (an empty namespace is an error). Source the file
and retry.

**A plan is refused with a namespace mismatch** - that's `--require-namespace`
doing its job: the files you passed resolve to a different namespace than the
one you asked for. Check you passed the right team's files and the right
`--require-namespace` value.

**`kongctl sync` for one team wants to delete models/policies from your other
files** - you synced a single file. Sync treats the files you pass as the
namespace's complete desired state for every collection they declare, so pass
all of that team's files together (or use `kongctl apply`, which never deletes).

**`kongctl delete` / `sync` won't remove a platform resource** - they are
`protected: true`. Set it to `false` in the file, `kongctl apply` it, then delete.

**Unknown field / `_defaults` namespace not honoured on an AI Gateway
resource** - federated ownership of AI Gateway children needs kongctl v1.23.0+.
Upgrade, then use `kongctl explain <resource_type>` to confirm the fields your
version accepts.

**`kongctl get ai-gateway consumer-groups ...` says unknown command** - the
exact subcommand names under `kongctl get ai-gateway` can vary by version;
run `kongctl get ai-gateway --help` to see what's actually available (this is
the same issue hit earlier with `policies`/`models` in use cases 3-4).

## Cleanup

```sh
./cleanup.sh
```

Two phases:

1. `kongctl delete`, run **once per namespace** (team-b, then team-a, then the
   platform team), each pointed at that team's YAML files. It removes every AI
   Gateway object the kit created - model providers, models, policies, auth
   strategies, consumers, consumer credentials, and the consumer group -
   with kongctl working out the dependency order inside each step. You'll see
   a plan and a confirmation prompt for **each** namespace before anything is
   deleted (these steps deliberately do **not** use `--auto-approve`). The
   platform team's resources are `protected: true`, so that step is expected to
   refuse - see the notes at the top of `cleanup.sh` to unprotect them first.
2. The quickstart installer's own teardown (`-d`), which destroys the whole
   Konnect control plane and local Docker data plane - a superset of step 1,
   including every namespace's resources. The script asks you to confirm
   before running it.

Step 1 is skipped automatically if `AI_GATEWAY_ID` isn't set (e.g. you're
cleaning up in a fresh shell that never ran the quickstart script this
session). `cleanup.sh` needs the namespace variables, so `source 00-setup.sh`
first.
