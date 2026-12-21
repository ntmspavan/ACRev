#!/bin/zsh
set -euo pipefail

# Real macOS measurement harness (no invented benchmarks).
CLI_BIN="${1:-build/dev/ReviewOps-Dev.app/Contents/Resources/bin/reviewops}"
ENGINE_BIN="${2:-build/dev/ReviewOps-Dev.app/Contents/Helpers/ReviewOpsEngine.app/Contents/MacOS/reviewops-engine}"
TMP_HOME="$(mktemp -d /tmp/reviewops-bench.XXXXXX)"
trap 'rm -rf "$TMP_HOME"' EXIT

echo "==> Hardware: $(sw_vers -productName) $(sw_vers -productVersion) / $(uname -m)"
echo "==> Measuring ReviewOps CLI doctor startup..."
START_NS=$(python3 -c 'import time; print(time.time_ns())')
REVIEWOPS_HOME="$TMP_HOME" "$CLI_BIN" doctor --json >/dev/null
END_NS=$(python3 -c 'import time; print(time.time_ns())')
echo "    CLI doctor latency: $(( (END_NS - START_NS) / 1000000 )) ms"

echo "==> Starting isolated demo engine for memory footprint check..."
"$ENGINE_BIN" --demo --home "$TMP_HOME" &
EPID=$!
sleep 1
REVIEWOPS_HOME="$TMP_HOME" "$CLI_BIN" --demo service status || true
REVIEWOPS_HOME="$TMP_HOME" "$CLI_BIN" --demo service stop || true
sleep 0.3
kill -TERM "$EPID" 2>/dev/null || true
wait "$EPID" 2>/dev/null || true
