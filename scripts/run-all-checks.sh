#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

node scripts/audit-public-snapshot.cjs
node scripts/test-p0-regression.cjs
node scripts/test-bitz-subscription.cjs
node scripts/verify-stability-invariants.cjs
node scripts/test-rpc-socket-lifecycle.cjs
node scripts/test-node-delay.cjs
node scripts/test-node-quality.cjs
node scripts/test-network-safeguards.cjs
echo "All public audit and regression checks passed."
