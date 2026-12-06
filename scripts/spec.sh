#!/usr/bin/env bash
# Run the Crystal specs against a built cedarling_uniffi library.
#
# Usage: scripts/spec.sh [spec-file...]
#
# Set CEDARLING_LIB_DIR to point at the directory containing
# libcedarling_uniffi.{dylib,so}; otherwise it is auto-detected.
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck source=scripts/_library.sh
source scripts/_library.sh

exec crystal spec "$@"
