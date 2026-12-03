#!/usr/bin/env bash
# Connects the VPN (profile: VPN_PROFILE, default koy; see vpn-lib.sh), runs
# docs/taxris/test_issue_individual_tin4.sh against TaxRIS, then always
# disconnects the VPN on exit (success, failure or Ctrl+C).
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
source "$DIR/vpn-lib.sh"
trap vpn_disconnect EXIT INT TERM
vpn_connect
echo "VPN connected. Running test..."
bash "$DIR/../docs/taxris/test_issue_individual_tin4.sh"
