#!/usr/bin/env bash
# Runs docs/taxris/<test script> ON the UAT server (SERVER_HOST in .uat.env,
# 172.16.0.247) over ssh, so TaxRIS is called from the server's network.
# Flow: connect VPN (profile: VPN_PROFILE, see vpn-lib.sh) -> ssh to the server -> run the script there
# -> disconnect the VPN on exit. Usage: [VPN_PROFILE=koy] ./scripts/run-taxris-test.sh [test_script ...]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$DIR/.."
source "$DIR/vpn-lib.sh"
# no args: run tin, tin2, tin3, tin4 and tin5
TESTS=("$@"); [ ${#TESTS[@]} -gt 0 ] || TESTS=(test_issue_individual_tin.sh test_issue_individual_tin2.sh test_issue_individual_tin3.sh test_issue_individual_tin4.sh test_issue_individual_tin5.sh)

[ -f "$ROOT/.uat.env" ] || { echo "Missing $ROOT/.uat.env" >&2; exit 1; }

# Read values literally (not `source`): the password may contain $ and #, which bash would expand/strip.
get() { tr -d '\r' < "$ROOT/.uat.env" | grep -m1 "^$1=" | cut -d= -f2-; }
SERVER_HOST="$(get SERVER_HOST)"; SERVER_USER="$(get SERVER_USER)"; SERVER_PASSWORD="$(get SERVER_PASSWORD)"
[ -n "$SERVER_HOST" ] && [ -n "$SERVER_USER" ] && [ -n "$SERVER_PASSWORD" ] \
  || { echo "SERVER_HOST/SERVER_USER/SERVER_PASSWORD must be set in .uat.env" >&2; exit 1; }

trap vpn_disconnect EXIT INT TERM
vpn_connect

# Each script is streamed to the remote bash's stdin; nothing is copied to the server.
for t in "${TESTS[@]}"; do
  echo "=== $t ==="
  sshpass -p "$SERVER_PASSWORD" ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 \
    "${SERVER_USER}@${SERVER_HOST}" 'bash -s' < "$ROOT/docs/taxris/$t" || echo "$t failed (exit $?)" >&2
done
