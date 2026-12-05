#!/usr/bin/env bash
# Lightweight unit-style tests for 00-set-ttm-limit.sh helpers.
# These tests do not require root or a real Proxmox host.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TTM_SCRIPT="${SCRIPT_DIR}/../scripts/00-set-ttm-limit.sh"

if [[ ! -f "$TTM_SCRIPT" ]]; then
  echo "ERROR: Cannot find $TTM_SCRIPT" >&2
  exit 1
fi

# Source the script in a way that only defines functions (by extracting them)
# For simplicity we re-implement the pure functions under test here and
# also do a dry-run smoke test of the real script.

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "PASS: $*"; }

# ---- Pure function tests (duplicated for isolation) ----
gb_to_pages() {
  local gb="$1"
  echo $(( gb * 1024 * 1024 * 1024 / 4096 ))
}

# 100 GB → 26214400 pages
[[ "$(gb_to_pages 100)" == "26214400" ]] || fail "gb_to_pages(100) != 26214400"
pass "gb_to_pages(100) = 26214400"

# 96 GB → 25165824 pages
[[ "$(gb_to_pages 96)" == "25165824" ]] || fail "gb_to_pages(96) != 25165824"
pass "gb_to_pages(96) = 25165824"

# 64 GB → 16777216 pages
[[ "$(gb_to_pages 64)" == "16777216" ]] || fail "gb_to_pages(64) != 16777216"
pass "gb_to_pages(64) = 16777216"

# ---- Script smoke tests (no root required for --help and --dry-run when possible) ----
# --help should exit 0
if "$TTM_SCRIPT" --help >/dev/null; then
  pass "--help exits 0"
else
  fail "--help did not exit 0"
fi

# --dry-run without root should still fail cleanly on require_root,
# but we can at least confirm the script is executable and parses args.
if [[ $EUID -eq 0 ]]; then
  if "$TTM_SCRIPT" --dry-run 100 >/dev/null; then
    pass "--dry-run 100 succeeded as root"
  else
    fail "--dry-run 100 failed as root"
  fi
else
  # Expected to fail on require_root; just make sure it doesn't crash badly
  if "$TTM_SCRIPT" --dry-run 100 2>&1 | grep -q "must be run as root"; then
    pass "--dry-run correctly requires root when not root"
  else
    fail "--dry-run did not produce expected root error"
  fi
fi

echo ""
echo "All tests passed."
