#!/usr/bin/env bash
# Rebuild cedarling_uniffi against uniffi 0.33 and regenerate src/bindings.
#
# Environment:
#   CEDARLING_RUST_DIR             jans-cedarling checkout (default ../jans/jans-cedarling)
#   CEDARLING_LIB_DIR              directory with the built library (default derived)
#   UNIFFI_BINDGEN_CRYSTAL_DIR     uniffi-bindgen-crystal checkout (default: use PATH)
#   PROFILE                        release (default) or debug
set -euo pipefail

cd "$(dirname "$0")/.."

rust_dir="${CEDARLING_RUST_DIR:-../jans/jans-cedarling}"
profile="${PROFILE:-release}"

if [ ! -f "$rust_dir/Cargo.toml" ]; then
    echo "error: no Cargo.toml at CEDARLING_RUST_DIR=$rust_dir" >&2
    exit 1
fi
rust_dir="$(cd "$rust_dir" && pwd)"
if ! command -v protoc >/dev/null; then
    echo "error: protoc is required to build Cedarling (install protobuf)" >&2
    exit 1
fi

# Upstream pins uniffi 0.32, whose metadata this generator cannot read.
python3 - "$rust_dir/Cargo.toml" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
patched = text.replace('uniffi = "0.32.1"', 'uniffi = "0.33.0"')
patched = patched.replace('uniffi_macros = "0.32.1"', 'uniffi_macros = "0.33.0"')
if patched != text:
    path.write_text(patched)
    print(f"patched {path} to uniffi 0.33")
PY

if [ "$profile" = "release" ]; then
    cargo build --manifest-path "$rust_dir/Cargo.toml" -p cedarling_uniffi --release
    target_dir="$rust_dir/target/release"
else
    cargo build --manifest-path "$rust_dir/Cargo.toml" -p cedarling_uniffi
    target_dir="$rust_dir/target/debug"
fi

lib="$target_dir/libcedarling_uniffi.dylib"
if [ ! -f "$lib" ]; then
    lib="$target_dir/libcedarling_uniffi.so"
fi
if [ ! -f "$lib" ]; then
    lib="$target_dir/cedarling_uniffi.dll"
fi
if [ ! -f "$lib" ]; then
    echo "error: cedarling_uniffi library not found in $target_dir" >&2
    exit 1
fi

if [ -n "${UNIFFI_BINDGEN_CRYSTAL_DIR:-}" ]; then
    bindgen=(
        cargo run --quiet
        --manifest-path "$UNIFFI_BINDGEN_CRYSTAL_DIR/Cargo.toml"
        -p uniffi-bindgen-crystal --
    )
elif command -v uniffi-bindgen-crystal >/dev/null; then
    bindgen=(uniffi-bindgen-crystal)
else
    echo "error: install uniffi-bindgen-crystal or set UNIFFI_BINDGEN_CRYSTAL_DIR" >&2
    exit 1
fi

out_dir="$(pwd)/src/bindings"
rm -rf src/bindings
mkdir -p src/bindings
# Run from the Rust workspace so `cargo metadata` can resolve crate roots for
# UDL metadata embedded in the library.
(
    cd "$rust_dir"
    "${bindgen[@]}" generate "$lib" "$out_dir"
)
crystal tool format src/bindings >/dev/null

echo "generated src/bindings from $lib"
echo "run scripts/spec.sh with CEDARLING_LIB_DIR=$target_dir"
