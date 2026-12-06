# cedarling

[![CI](https://github.com/dsisnero/cedarling/actions/workflows/ci.yml/badge.svg)](https://github.com/dsisnero/cedarling/actions/workflows/ci.yml)

Crystal bindings for the [Cedarling](https://docs.jans.io/head/cedarling/)
policy decision point, generated with
[uniffi-bindgen-crystal](https://github.com/dsisnero/uniffi-bindgen-crystal)
from Cedarling's UniFFI interface.

Cedarling evaluates [Cedar](https://www.cedarpolicy.com/) policies for
authorization decisions. These bindings expose the `init`, `authz` and `log`
interfaces: load a policy store from JSON or a file, authorize unsigned
requests (single or batch), and read or drain the decision logs.

- **Generated, not hand-written:** `src/bindings/` is produced from the crate's
  UniFFI metadata; `src/cedarling.cr` only re-exports constructors and common
  types.
- **Full surface:** objects (`Cedarling`), records (`EntityData`, `JsonValue`,
  `AuthorizeResult`, ...), enums (`Decision`, `DropReason`, ...), errors
  (`CedarlingError`, `DataError`, `LogError`, ...) and batch/multi-issuer APIs.
- **Self-contained:** the generated runtime is vendored in `src/bindings/`, so
  the shard needs no other Crystal dependency.

## Status

Upstream Cedarling pins `uniffi` 0.32, while this generator targets UniFFI 0.33.
The bindings are generated from a Cedarling build with `uniffi`/`uniffi_macros`
bumped to 0.33 (no source changes were needed). The native library and the
bindings must be built from that patched tree; the contract-version check
enforces it at load time.

## Requirements

- Crystal 1.22.3 or newer
- A built `libcedarling_uniffi` shared library
- Rust 1.95+ (the crate's toolchain) and `protoc`, only when building Cedarling
  or regenerating the bindings

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     cedarling:
       github: dsisnero/cedarling
   ```

2. Run `shards install`

3. Point the loader at the native library:

   ```sh
   export LD_LIBRARY_PATH=/path/to/cedarling/target/release   # Linux
   export DYLD_LIBRARY_PATH=/path/to/cedarling/target/release # macOS
   ```

## Building the native library

The upstream source lives in the Janssen monorepo. A sparse checkout of
`jans-cedarling` is enough:

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/JanssenProject/jans.git
cd jans
git sparse-checkout set jans-cedarling
cd jans-cedarling
```

The UniFFI version must be 0.33 to match these bindings:

```sh
# uniffi = "0.32.1"      -> uniffi = "0.33.0"
# uniffi_macros = "0.32.1" -> uniffi_macros = "0.33.0"
$EDITOR Cargo.toml
cargo build -p cedarling_uniffi --release
```

`scripts/generate.sh` automates the version bump, build and binding
regeneration.

## Usage

```crystal
require "cedarling"
require "json"

config = JSON.parse(File.read("bootstrap.json")).as_h
config["CEDARLING_POLICY_STORE_LOCAL_FN"] = JSON::Any.new("/abs/path/policy-store.yaml")
config["CEDARLING_LOG_TYPE"] = JSON::Any.new("memory")

cedarling = Cedarling.load_from_json(config.to_json)

resource = Cedarling::EntityData.from_json(%({
  "cedar_entity_mapping": { "entity_type": "Jans::Issue", "id": "some_id" },
  "app_id": "admin_ui_id",
  "name": "My App",
  "permission": "view_clients",
  "sub": "user-123"
}))

principal = Cedarling::EntityData.from_json(%({
  "cedar_entity_mapping": { "entity_type": "Jans::TestPrincipal1", "id": "user-123" },
  "is_ok": true
}))

result = cedarling.authorize_unsigned(
  principal,
  %(Jans::Action::"UpdateTestPrincipal"),
  resource,
  Cedarling::JsonValue.new("{}"),
)

puts result.decision # => true

logs = cedarling.pop_logs
cedarling.close
```

Other entry points:

- `Cedarling.load_from_file(path)` — bootstrap configuration file.
- `Cedarling.load_from_json_with_archive_bytes(config, bytes)` — bootstrap JSON
  plus a `.cjar` archive for hosts that cannot pass a policy store path.
- `cedarling.authorize_unsigned_batch(principal, items)` — batch requests.
- `cedarling.authorize_multi_issuer(...)` — multi-issuer requests.
- `cedarling.get_log_by_id`, `get_log_ids`, `get_logs_by_tag`,
  `get_logs_by_request_id`, `pop_logs`.

The complete API is in `src/bindings/cedarling_uniffi.cr`; `CedarlingUniffi`
holds every generated type, and `Cedarling` aliases the common ones.

### Fibers

Cedarling's policy engine guards evaluation with
`stacker::remaining_stack()`. That call misreads Crystal fiber stacks, so any
Cedarling call made from a `spawn`ed fiber fails with `recursion limit
reached` / `AuthorizationFailed`. Calls from the main fiber and from `Thread`s
work. Fiber-based servers (Kemal, Lucky, ...) should use the helper, which
runs the block on a dedicated thread:

```crystal
decision = Cedarling.on_thread do
  cedarling.authorize_unsigned(principal, action, resource, context).decision
end
```

## Development

```sh
scripts/spec.sh          # run the specs against the built library
scripts/generate.sh      # rebuild Cedarling + regenerate src/bindings
```

`scripts/spec.sh` uses `CEDARLING_LIB_DIR` when set, otherwise the first
`libcedarling_uniffi` it finds in `../jans/jans-cedarling/target/{release,debug}`.

The specs load the policy store from `spec/fixtures/` and exercise
`load_from_json`, `load_from_file`, `authorize_unsigned`, the in-memory log API
and the error path for an invalid configuration.

## Regenerating the bindings

`scripts/generate.sh` expects:

- `CEDARLING_RUST_DIR` — path to `jans-cedarling` (default
  `../jans/jans-cedarling`)
- `uniffi-bindgen-crystal` on `PATH`, or `UNIFFI_BINDGEN_CRYSTAL` pointing at
  the binary (default `cargo run --manifest-path ... --` from a checkout)

The script bumps `uniffi`/`uniffi_macros` to 0.33 in the crate's workspace,
builds `cedarling_uniffi` in release mode, regenerates `src/bindings/` and
formats the output.

## Contributing

1. Fork it (<https://github.com/dsisnero/cedarling/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [Dominic Sisneros](https://github.com/dsisnero) - creator and maintainer

## License

The shard is MIT licensed. The bindings are generated from Cedarling, which is
Apache-2.0 licensed.
