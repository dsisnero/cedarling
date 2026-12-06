#!/usr/bin/env bash
# Fail if a public Cedarling method is missing from README.md.
#
# The interface reference must cover every method generated from the UniFFI
# interface, otherwise users cannot find the full API.
set -euo pipefail

cd "$(dirname "$0")/.."

python3 - <<'PY'
import pathlib
import re
import sys

source = pathlib.Path("src/bindings/cedarling_uniffi.cr").read_text()
readme = pathlib.Path("README.md").read_text()

start = source.index("  class Cedarling\n")
end = source.index("\n  module FfiConverterTypeCedarling", start)
body = source[start:end]

skip = {"wrap", "finalize", "clone_handle", "initialize"}
methods = sorted(
    {
        match.group(2)
        for match in re.finditer(r"^    def (self\.)?(\w+)", body, re.M)
        if match.group(2) not in skip
    }
)

missing = [name for name in methods if name not in readme]
if missing:
    print("README.md is missing methods: " + ", ".join(missing), file=sys.stderr)
    sys.exit(1)

print(f"README documents all {len(methods)} Cedarling methods")
PY
