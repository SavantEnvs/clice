#!/usr/bin/env bash
# Stands in for bazel/workspace_status.mjs (which needs node): the same two stable keys.
c=$(git -C "$(dirname "$0")/.." rev-parse --short=10 HEAD 2>/dev/null || echo unknown)
echo "STABLE_CLICE_VERSION 1.0.0+$c"
echo "STABLE_CLICE_COMMIT $c"
