#!/usr/bin/env bash
# Prints your NordLynx (WireGuard) private key for gluetun.
#
# 1. Log in at https://my.nordaccount.com
# 2. NordVPN -> "Set up NordVPN manually" -> generate an access token
# 3. Run:  ./get-nord-key.sh YOUR_ACCESS_TOKEN
# 4. Paste the key into /srv/homelab/.env as NORD_WIREGUARD_KEY=...
#
# The key is a password - don't share it or commit it anywhere.
set -euo pipefail

TOKEN="${1:-}"
[[ -n "$TOKEN" ]] || { echo "Usage: $0 YOUR_NORD_ACCESS_TOKEN"; exit 1; }
command -v jq >/dev/null || { echo "Needs jq:  sudo apt install jq"; exit 1; }

RESPONSE="$(curl -fsS -u "token:${TOKEN}" \
  https://api.nordvpn.com/v1/users/services/credentials)" \
  || { echo "Request failed - check the token (they expire) and try again."; exit 1; }

KEY="$(jq -r '.nordlynx_private_key // empty' <<<"$RESPONSE")"
[[ -n "$KEY" ]] || { echo "No key in the response. Make sure your NordVPN subscription is active."; exit 1; }

echo "$KEY"
