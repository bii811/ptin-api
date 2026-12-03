#!/bin/bash
# Shared VPN helpers, sourced by every script that needs the tunnel.
# Pick the profile with VPN_PROFILE=<name> (default: koy), e.g.
#   VPN_PROFILE=koy ./scripts/vpn-connect.sh
# Profile passwords: efiling is inline; koy reads VPN_PASS_KOY from .uat.env (untracked).
# Provides: vpn_connect, vpn_disconnect.
_VPN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VPN_PID_FILE="/tmp/vpn.pid"

# literal read (passwords may contain $ and #), not `source`
_vpn_env() { tr -d '\r' < "$_VPN_ROOT/.uat.env" 2>/dev/null | grep -m1 "^$1=" | cut -d= -f2- || true; }

_vpn_load_profile() {
  case "${VPN_PROFILE:-koy}" in
    efiling)
      VPN_HOST="115.84.65.34:10443"; VPN_USER="poulim"; VPN_PASS="pl@123456"
      VPN_CERT="pin-sha256:1V7B8PMKMj+0TM7gJlRciLwI0Qt2M1x9iw4oBU4d4wA=" ;;
    koy)
      VPN_HOST="202.137.147.104:20443"; VPN_USER="koy"; VPN_PASS="$(_vpn_env VPN_PASS_KOY)"
      VPN_CERT="pin-sha256:nxiUopF8y7+JG+n6H4wFP1Gsv5QV87SF4rEp6X5RqbU="
      [ -n "$VPN_PASS" ] || { echo "VPN_PASS_KOY missing in .uat.env" >&2; return 1; } ;;
    *) echo "Unknown VPN_PROFILE '${VPN_PROFILE}' (koy|efiling)" >&2; return 1 ;;
  esac
}

# Connect (no-op if openconnect is already running).
vpn_connect() {
  if pgrep -x openconnect >/dev/null 2>&1; then echo "VPN already connected."; return; fi
  _vpn_load_profile || return 1
  echo "Connecting to VPN profile '${VPN_PROFILE:-koy}' ($VPN_HOST)..."
  echo "$VPN_PASS" | sudo openconnect --background --pid-file="$VPN_PID_FILE" \
    --protocol=fortinet --servercert "$VPN_CERT" \
    --user="$VPN_USER" --passwd-on-stdin "$VPN_HOST"
  sleep 5
}

vpn_disconnect() {
  echo; echo "Disconnecting VPN..."
  if [ -f "$VPN_PID_FILE" ]; then
    local pid; pid="$(cat "$VPN_PID_FILE")"
    sudo kill "$pid" 2>/dev/null && echo "Killed VPN process (pid $pid)." || echo "No process for pid $pid (already down?)."
    rm -f "$VPN_PID_FILE"
  elif pid="$(pgrep -x openconnect)"; then
    sudo kill $pid; echo "Killed openconnect process(es): $pid"
  else
    echo "No openconnect process found."
  fi
}
