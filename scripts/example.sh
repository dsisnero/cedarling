#!/usr/bin/env bash
# Run examples/basic against a built cedarling_uniffi library.
#
# Usage: scripts/example.sh [example-directory]
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck source=scripts/_library.sh
source scripts/_library.sh

example="${1:-examples/basic}"
exec crystal run "$example/run.cr"
