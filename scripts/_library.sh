#!/usr/bin/env bash
# Sourced helper: locate libcedarling_uniffi and export the link/load paths.
#
# Honors CEDARLING_LIB_DIR; otherwise looks in
# ../jans/jans-cedarling/target/{release,debug}.
# shellcheck shell=bash

lib_dir="${CEDARLING_LIB_DIR:-}"
if [ -z "$lib_dir" ]; then
    for candidate in \
        ../jans/jans-cedarling/target/release \
        ../jans/jans-cedarling/target/debug; do
        if [ -e "$candidate/libcedarling_uniffi.dylib" ] ||
            [ -e "$candidate/libcedarling_uniffi.so" ]; then
            lib_dir="$candidate"
            break
        fi
    done
fi

if [ -z "$lib_dir" ]; then
    echo "error: libcedarling_uniffi not found; set CEDARLING_LIB_DIR" >&2
    echo "       build it with scripts/generate.sh (see README)" >&2
    exit 1
fi

export CEDARLING_LIB_DIR="$lib_dir"
export CRYSTAL_LIBRARY_PATH="$lib_dir"
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$lib_dir"
export DYLD_LIBRARY_PATH="${DYLD_LIBRARY_PATH:+$DYLD_LIBRARY_PATH:}$lib_dir"
