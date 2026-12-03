#!/bin/bash
# Connects the VPN and hangs in the foreground until Ctrl+C (then disconnects).
# Usage: [VPN_PROFILE=koy|efiling] ./scripts/vpn-connect.sh [profile]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/vpn-lib.sh"
[ $# -gt 0 ] && VPN_PROFILE="$1"
trap vpn_disconnect EXIT INT TERM
vpn_connect
echo "VPN connected. Press Ctrl+C to disconnect and exit."
while true; do sleep 3600; done
