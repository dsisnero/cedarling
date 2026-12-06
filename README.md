# cedarling

[![CI](https://github.com/dsisnero/cedarling/actions/workflows/ci.yml/badge.svg)](https://github.com/dsisnero/cedarling/actions/workflows/ci.yml)

Crystal bindings for the [Cedarling](https://docs.jans.io/head/cedarling/)
policy decision point, generated with
[uniffi-bindgen-crystal](https://github.com/dsisnero/uniffi-bindgen-crystal)
from Cedarling's UniFFI interface.

Cedarling evaluates [Cedar](https://docs.cedarpolicy.com/) policies locally and
answers one question: *should this application allow this action on this
resource for this principal?* It loads a **policy store** (Cedar schema,
policies, optionally trusted issuers and default entities) at startup and then
serves authorization requests with no network round-trip per decision.

- **Generated, not hand-written:** `src/bindings/` is produced from the crate's
  UniFFI metadata; `src/cedarling.cr` only re-exports constructors and common
  types.
- **Full surface:** objects (`Cedarling`), records (`EntityData`, `JsonValue`,
  `AuthorizeResult`, ...), enums (`Decision`, `DropReason`, ...), errors
  (`CedarlingError`, `AuthorizeError`, `DataError`, `LogError`, ...), unsigned
  and multi-issuer authorization, batch authorization, logs, the context data
  API and metrics.
- **Self-contained:** the generated runtime is vendored in `src/bindings/`, so
  the shard needs no other Crystal dependency.

## Contents

- [Status](#status)
- [Requirements](#requirements)
- [Building the native library](#building-the-native-library)
- [Installing the shard](#installing-the-shard)
- [Quick start](#quick-start)
- [Policy stores](#policy-stores)
- [Writing policies](#writing-policies)
- [Bootstrap configuration](#bootstrap-configuration)
- [Authorization methods](#authorization-methods)
- [Logs](#logs)
- [Running Cedarling from Crystal](#running-cedarling-from-crystal)
- [API map](#api-map)
- [Regenerating the bindings](#regenerating-the-bindings)
- [Troubleshooting](#troubleshooting)
- [Vendor documentation](#vendor-documentation)

## Status

Upstream Cedarling currently pins `uniffi` 0.32, while this generator targets
UniFFI 0.33. These bindings are generated from a Cedarling build with
`uniffi`/`uniffi_macros` bumped to 0.33; no Cedarling source changes were
needed. The native library and `src/bindings/` must be built together — the
contract-version check rejects a mismatched library at load time.

| cedarling (shard) | uniffi-bindgen-crystal | uniFFI | Cedarling |
| --- | --- | --- | --- |
| 0.1 | 0.1 | 0.33 | main (`jans-cedarling`) |

## Requirements

- Crystal 1.22.3 or newer
- A built `libcedarling_uniffi` shared library
- Rust 1.95+ (the crate's toolchain), `protoc`, and `git` only when building
  Cedarling or regenerating the bindings

## Building the native library

Cedarling lives in the Janssen monorepo. A sparse checkout of `jans-cedarling`
is enough:

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/JanssenProject/jans.git
cd jans
git sparse-checkout set jans-cedarling
cd jans-cedarling
```

`protoc` is required (the crate builds gRPC support by default):

```sh
brew install protobuf            # macOS
sudo apt-get install protobuf-compiler libgc-dev libpcre2-dev   # Debian/Ubuntu
```

Match the UniFFI version used by these bindings (0.33):

```sh
# In jans-cedarling/Cargo.toml:
#   uniffi = "0.32.1"        -> uniffi = "0.33.0"
#   uniffi_macros = "0.32.1" -> uniffi_macros = "0.33.0"
cargo build -p cedarling_uniffi --release
```

The library is `target/release/libcedarling_uniffi.dylib` (macOS) or
`.so` (Linux). `scripts/generate.sh` performs the version bump, build and
binding regeneration for you.

## Installing the shard

```yaml
dependencies:
  cedarling:
    github: dsisnero/cedarling
```

```sh
shards install
```

Because the bindings are generated for a specific native library, the shard
does not compile the Rust library. Point the loader at it before running:

```sh
export LD_LIBRARY_PATH=/path/to/jans-cedarling/target/release   # Linux
export DYLD_LIBRARY_PATH=/path/to/jans-cedarling/target/release # macOS
```

## Quick start

A complete, runnable example lives in
[`examples/basic/`](examples/basic): a directory policy store, a bootstrap
config and a Crystal program that prints one allow and one deny.

```sh
CEDARLING_LIB_DIR=/path/to/target/release scripts/example.sh
```

The script sets `CRYSTAL_LIBRARY_PATH` and the loader path for you; running
directly with `crystal run examples/basic/run.cr` works too once those are set.

```crystal
require "cedarling"
require "json"

config = JSON.parse(File.read("bootstrap.json")).as_h
config["CEDARLING_POLICY_STORE_LOCAL_FN"] = JSON::Any.new("/abs/path/policy-store")

cedarling = Cedarling.load_from_json(config.to_json)

principal = Cedarling::EntityData.from_json(%({
  "cedar_entity_mapping": { "entity_type": "Jans::TestPrincipal", "id": "alice" },
  "sub": "alice",
  "is_ok": true
}))

resource = Cedarling::EntityData.from_json(%({
  "cedar_entity_mapping": { "entity_type": "Jans::Issue", "id": "ticket-10101" },
  "sub": "alice",
  "app_id": "admin_ui",
  "name": "Printer on fire",
  "permission": "view_clients"
}))

result = cedarling.authorize_unsigned(
  principal,
  %(Jans::Action::"UpdateTestPrincipal"),
  resource,
  Cedarling::JsonValue.new("{}"),
)

puts result.decision # => true
cedarling.close
```

`EntityData` is the Cedarling entity format: `cedar_entity_mapping` selects the
Cedar entity type and id, every other field becomes an entity attribute. The
attributes must match the policy store's schema (strict validation is on by
default).

## Policy stores

Cedarling loads one of:

| Source | Property | Format |
| --- | --- | --- |
| Local path | `CEDARLING_POLICY_STORE_LOCAL_FN` | Directory, `.cjar` archive, or `.yaml`/`.yml` (test suites) |
| Remote URL | `CEDARLING_POLICY_STORE_URI` | `.cjar` or ZIP archive |
| Inline string | `CEDARLING_POLICY_STORE_LOCAL` | Inline YAML (test suites) |

### Directory format (recommended)

```text
policy-store/
├── metadata.json            # required: spec version, Cedar version, store id
├── schema.cedarschema       # required in strict mode (or schemas/*.cedarschema)
├── policies/                # required: one or more *.cedar files
│   ├── allow-update.cedar
│   └── deny-other.cedar
├── templates/               # optional: Cedar policy templates
├── entities/                # optional: default entities (JSON arrays)
└── trusted-issuers.json     # optional: accepted token types (multi-issuer)
```

`metadata.json`:

```json
{
  "policy_store_spec_version": 2,
  "cedar_version": "4.4.0",
  "policy_store": {
    "id": "7f3a9c21d4e8b560",
    "name": "My Application Policies",
    "version": "1.0.0"
  }
}
```

- `policy_store_spec_version` is the store layout version (currently 2).
- `policy_store.id` must be 8-64 hex characters.
- Each file with more than one policy needs `@id("...")` on every policy; a
  single-policy file may omit it and the file name becomes the policy id.

Package a directory as a Cedar Archive for distribution:

```sh
cd policy-store && zip -r ../policy-store.cjar .
```

### YAML format (test suites only)

The single-file YAML store used by the upstream fixtures (and by this shard's
`spec/fixtures/policy-store.yaml`) is supported **only for test suites**:

```yaml
cedar_version: v4.0.0
policy_stores:
  a1bf93115de86de760ee0bea1d529b521489e5a11747:
    name: Test store
    schema: <base64 or {encoding, content_type, body}>
    policies:
      allow-read:
        description: allow reads
        policy_content:
          encoding: none
          content_type: cedar
          body: "permit(principal, action == Jans::Action::\"Read\", resource);"
    trusted_issuers: { ... }
```

Use the directory format in production.

### Default entities

Static entities in `entities/*.json` (or `default_entities` in YAML) are loaded
at startup and available to every request. When a request entity has the same
UID as a default entity, **the default entity wins**, so policy-store data
cannot be overwritten by caller-supplied data.

## Writing policies

Cedar policies are text files with a scope (`principal`, `action`, `resource`)
and optional `when`/`unless` conditions. Every policy must end with `;`.
Evaluation combines all matching policies:

- at least one `permit` and **zero** `forbid` → `Allow`;
- any `forbid` → `Deny` (explicit deny always wins);
- no matching `permit` → `Deny` (implicit deny).

### 1. Define the schema

The schema is what lets Cedarling validate requests and policies. A minimal
schema for the example:

```cedar
namespace Jans {
  entity TestPrincipal = {
    sub: String,
    is_ok: Bool
  };

  entity Issue = {
    sub: String,
    app_id: String,
    name: String,
    permission: String
  };

  action "UpdateTestPrincipal" appliesTo {
    principal: [TestPrincipal],
    resource: [Issue]
  };
}
```

Attribute names must match the JSON sent in `EntityData`. Actions are grouped
in `action ... appliesTo { principal: [...], resource: [...], context: {...} }`.
In token-based deployments the schema also declares token entities
(`Jans::Access_token`, `Jans::Id_token`, ...) and `context: { access_token: ... }`
for actions that use them.

### 2. Write the policies

```cedar
// Permit a principal to update an issue it owns.
@id("allow-update-own-issue")
permit(
  principal is Jans::TestPrincipal,
  action == Jans::Action::"UpdateTestPrincipal",
  resource is Jans::Issue
)
when {
  principal.sub == resource.sub
};
```

```cedar
// Explicit deny for everything else: it always overrides a permit.
@id("deny-update-other-issue")
forbid(
  principal is Jans::TestPrincipal,
  action == Jans::Action::"UpdateTestPrincipal",
  resource is Jans::Issue
)
when {
  principal.sub != resource.sub
};
```

Scope and condition syntax:

```cedar
principal                     // any principal
principal == User::"alice"    // one entity
principal is User             // any entity of that type
principal in Group::"admins"  // membership in a hierarchy
action in [Action::"read", Action::"write"]
resource is Document

when { resource.owner == principal.sub }
unless { principal.suspended }
when { context.time < 1719266610 }
when { context has tokens.acme_access_token &&
       context.tokens.acme_access_token.hasTag("scope") &&
       context.tokens.acme_access_token.getTag("scope").contains("read:documents") }
```

Annotations (`@id`, `@advice`, ...) are arbitrary metadata; Cedarling reports
policy ids from the decision diagnostics and exposes the annotations through
the policy APIs.

### 3. Validate the store

The vendor ships `cedarling-cli validate`, which checks the schema, policies,
trusted issuers and store layout before you deploy:

```sh
cd jans-cedarling
cargo run -p cedarling-cli -- validate --policy-store /path/to/policy-store
```

Run it with `--strict` in CI: unknown keys (for example a misspelled
`required_claims`) are otherwise ignored.

## Bootstrap configuration

Cedarling is configured with a JSON object passed to `Cedarling.load_from_json`
or a JSON file passed to `Cedarling.load_from_file`. The most useful keys:

| Property | Values / default | Purpose |
| --- | --- | --- |
| `CEDARLING_APPLICATION_NAME` | required | Human-friendly instance name |
| `CEDARLING_POLICY_STORE_LOCAL_FN` | path | Load a local directory/`.cjar`/YAML store |
| `CEDARLING_POLICY_STORE_URI` | URL | Fetch a `.cjar` store over HTTPS |
| `CEDARLING_LOG_TYPE` | `off` (default), `memory`, `std_out` | Where decision/system logs go |
| `CEDARLING_LOG_LEVEL` | `WARN` (default) | Minimum level for system logs |
| `CEDARLING_LOG_TTL` | seconds, required for `memory` | Log retention |
| `CEDARLING_JWT_SIG_VALIDATION` | `enabled` (default) | Verify JWT signatures |
| `CEDARLING_JWT_STATUS_VALIDATION` | `enabled` (default) | Check token status lists |
| `CEDARLING_JWT_SIGNATURE_ALGORITHMS_SUPPORTED` | e.g. `["RS256", "ES256"]` | Accepted algorithms |
| `CEDARLING_LOCAL_JWKS` | path | Local JWKS for development/air-gapped use |
| `CEDARLING_STRICT_SCHEMA_VALIDATION` | `enabled` (default) | Require and enforce a schema |
| `CEDARLING_POLICY_STORE_REFRESH_INTERVAL` | seconds, default `0` | Background refresh for URL stores |
| `CEDARLING_DATA_STORE_MAX_ENTRIES` | default `10000` | Context data API entries |
| `CEDARLING_TRACE` | `disabled` (default) | Emit signed TRACE records to Lock Server |
| `CEDARLING_LOCK` | `disabled` (default) | Lock Server integration |
| `CEDARLING_METRICS_COLLECTION` | `disabled` (default) | Local metrics for `drain_metrics` |

Full descriptions and defaults are in the vendor
[Properties reference](https://docs.jans.io/head/cedarling/reference/cedarling-properties/).

Example:

```json
{
  "CEDARLING_APPLICATION_NAME": "my-service",
  "CEDARLING_POLICY_STORE_LOCAL_FN": "/etc/cedarling/policy-store",
  "CEDARLING_LOG_TYPE": "memory",
  "CEDARLING_LOG_TTL": 300,
  "CEDARLING_LOG_LEVEL": "INFO",
  "CEDARLING_JWT_SIG_VALIDATION": "enabled",
  "CEDARLING_JWT_SIGNATURE_ALGORITHMS_SUPPORTED": ["RS256", "ES256"]
}
```

## Authorization methods

### Unsigned (`authorize_unsigned`)

Use when the application has already authenticated the caller and wants to pass
entity data directly. No token validation is performed.

```crystal
result = cedarling.authorize_unsigned(
  principal,                             # EntityData? (nil = partial evaluation)
  %(Jans::Action::"UpdateTestPrincipal"),# action UID
  resource,                              # EntityData
  Cedarling::JsonValue.new("{}"),        # context (JSON object)
)
result.decision     # Bool
result.request_id   # String, also used in the decision log
result.response     # Cedar Response with diagnostics
```

Passing `nil` for the principal runs Cedar's partial evaluator. Policies that
do not depend on the principal can still allow; if a residual policy could
allow, Cedarling fails closed and returns `Deny`.

### Multi-issuer (`authorize_multi_issuer`)

Validates JWTs from the store's trusted issuers and exposes each token to
policies as `context.tokens.{issuer}_{token_type}`.

```crystal
tokens = [
  Cedarling::TokenInput.new("Jans::Access_token", access_token_jwt),
  Cedarling::TokenInput.new("Jans::Id_token", id_token_jwt),
]

result = cedarling.authorize_multi_issuer(
  tokens,
  %(Jans::Action::"Read"),
  resource,
  nil, # context is optional (JsonValue?)
)
result.decision
result.dropped_tokens # tokens that failed validation, with reasons
```

A policy that depends on a token must require it, because failing tokens are
dropped instead of failing the request:

```cedar
forbid(principal, action, resource) unless { context has tokens.jans_access_token };
```

### Batch

`authorize_unsigned_batch` and `authorize_multi_issuer_batch` evaluate many
`{resource, action, context}` items against one entity/token snapshot:

```crystal
items = [
  Cedarling::BatchItem.new(resource_one, %(Jans::Action::"Read")),
  Cedarling::BatchItem.new(resource_two, %(Jans::Action::"Update"), Cedarling::JsonValue.new("{}")),
]

response = cedarling.authorize_unsigned_batch(principal, items)
response.batch_id # also the request id of the per-item log entries

response.results.each do |slot|
  case slot
  when CedarlingUniffi::BatchItemUnsignedOutcome::Success
    puts "decision=#{slot.result.decision}"
  when CedarlingUniffi::BatchItemUnsignedOutcome::Failed
    puts "item #{slot.error.item_index}: #{slot.error.category} (#{slot.error.message})"
  end
end
```

Result slots preserve the input order; a per-item failure does not fail the
whole batch.

### Options and TRACE

Pass `Cedarling::AuthorizeOptions` as the last argument to attach the TRACE
execution context (when TRACE is enabled):

```crystal
trace = Cedarling::TraceContext.new(
  execution_id: "01J9Z3K4N6Q8R0S2T4V6W8X0Y2",
  execution_authority: "https://gateway.example.com",
  workload_id: "billing-service",
)

cedarling.authorize_unsigned(principal, action, resource, context,
  Cedarling::AuthorizeOptions.new(trace))
```

## Logs

Set `CEDARLING_LOG_TYPE` to `memory` (with a TTL) to keep decision and system
logs in process, or `std_out` to stream them; `off` discards them.

```crystal
cedarling.get_log_ids                 # Array(String)
cedarling.get_log_by_id(id)           # JSON string
cedarling.get_logs_by_tag("Decision") # by log_kind / level
cedarling.get_logs_by_request_id(result.request_id)
cedarling.get_logs_by_request_id_and_tag(result.request_id, "Decision")
cedarling.pop_logs                    # drain everything
```

## Running Cedarling from Crystal

Cedarling's policy engine (`cedar-policy`) checks the remaining stack with
`stacker` before evaluation. That check **misreads Crystal fiber stacks**, so
calling any Cedarling method from a `spawn`ed fiber fails with
`recursion limit reached` / `AuthorizationFailed`, while calls from the main
fiber and from `Thread`s work. Fiber-based servers (Kemal, Lucky, Athena, ...)
should use the helper, which runs the block on a dedicated thread:

```crystal
decision = Cedarling.on_thread do
  cedarling.authorize_unsigned(principal, action, resource, context).decision
end
```

Close the instance when the service shuts down to release the Rust `Arc` and
flush logs:

```crystal
cedarling.close
# or, when the process owns the instance exclusively:
cedarling.shut_down
```

## API map

| Crystal | Purpose |
| --- | --- |
| `Cedarling.load_from_json(config)` | bootstrap from a JSON string |
| `Cedarling.load_from_file(path)` | bootstrap from a JSON file |
| `Cedarling.load_from_json_with_archive_bytes(config, bytes)` | bootstrap + `.cjar` bytes |
| `Cedarling.on_thread { ... }` | run on a thread (fiber-safe) |
| `Cedarling::EntityData.from_json(json)` | principal/resource entities |
| `Cedarling::JsonValue.new(json)` | context / data values |
| `authorize_unsigned(principal?, action, resource, context, options?)` | unsigned authz |
| `authorize_unsigned_batch(principal?, items, options?)` | unsigned batch |
| `authorize_multi_issuer(tokens, action, resource, context?, options?)` | JWT authz |
| `authorize_multi_issuer_batch(tokens, items, options?)` | JWT batch |
| policy introspection / annotations | not in the current Cedarling UniFFI crate; use `cedarling-cli` or the Rust API |
| `push_data_ctx`, `get_data_ctx`, `list_data_ctx`, `remove_data_ctx`, `clear_data_ctx` | context data API |
| `get_stats_ctx` | data store statistics |
| `drain_metrics` | metrics snapshot |
| `policy_store_id`, `loaded_trusted_issuer_ids`, `failed_trusted_issuer_ids`, `is_trusted_issuer_loaded_by_*` | store and issuer status |
| `pop_logs`, `get_log_by_id`, `get_log_ids`, `get_logs_by_*` | logs |

Every generated type lives in `CedarlingUniffi`; `Cedarling` aliases the common
ones (`EntityData`, `JsonValue`, `AuthorizeResult`, `BatchItem`,
`TokenInput`, errors).

## Regenerating the bindings

```sh
scripts/generate.sh
```

Environment variables:

- `CEDARLING_RUST_DIR` — `jans-cedarling` checkout (default
  `../jans/jans-cedarling`)
- `UNIFFI_BINDGEN_CRYSTAL_DIR` — `uniffi-bindgen-crystal` checkout (default:
  use the binary on `PATH`)
- `PROFILE` — `release` (default) or `debug`

The script bumps `uniffi`/`uniffi_macros` to 0.33 if needed, builds
`cedarling_uniffi`, regenerates `src/bindings/`, and formats the output.

Run the specs against a built library with:

```sh
CEDARLING_LIB_DIR=/path/to/target/release scripts/spec.sh
```

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `libcedarling_uniffi.so: cannot open shared object file` | Set `LD_LIBRARY_PATH` (Linux) / `DYLD_LIBRARY_PATH` (macOS) to the library directory |
| `ContractMismatchError` | The library was built with another UniFFI version; rebuild it against 0.33 |
| `ChecksumMismatchError` | The library and `src/bindings/` are out of sync; regenerate |
| `recursion limit reached` / `AuthorizationFailed` from a fiber | Use `Cedarling.on_thread { ... }` |
| `Failed to read file '.../._allow-...cedar'` | macOS AppleDouble files in the policy store; remove them (`find policy-store -name '._*' -delete`) |
| `InitializationFailed: ... schema ...` | The request entity attributes do not match `schema.cedarschema` |

## Vendor documentation

- [UniFFI binding for Cedarling](https://docs.jans.io/head/cedarling/developer/mobile-apps/cedarling-uniffi/)
  — the interface these bindings expose.
- [Authorization](https://docs.jans.io/head/cedarling/reference/cedarling-authz/) —
  unsigned, multi-issuer, batch, options and TRACE.
- [Policy Store](https://docs.jans.io/head/cedarling/reference/cedarling-policy-store/) —
  directory, `.cjar`, YAML formats and trusted issuers.
- [Properties](https://docs.jans.io/head/cedarling/reference/cedarling-properties/) —
  every bootstrap property.
- [Entities](https://docs.jans.io/head/cedarling/reference/cedarling-entities/),
  [JWT Validation](https://docs.jans.io/head/cedarling/reference/cedarling-jwt-validation/),
  [Logs](https://docs.jans.io/head/cedarling/reference/cedarling-logs/).
- [Cedar policy language](https://docs.cedarpolicy.com/policies/syntax-policy.html)
  — permit/forbid, scope, conditions and annotations.

## Contributing

1. Fork it (<https://github.com/dsisnero/cedarling/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

Generated code changes belong in a separate commit from hand-written changes so
the regeneration diff stays reviewable.

## License

The shard is MIT licensed. The bindings are generated from Cedarling, which is
Apache-2.0 licensed.
