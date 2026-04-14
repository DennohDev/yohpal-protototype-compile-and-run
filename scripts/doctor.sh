#!/usr/bin/env bash
set -e
for cmd in docker docker-compose openssl node flutter; do
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "OK: $cmd"
  else
    echo "MISSING: $cmd"
  fi
done
echo "Remember to set ANNOUNCED_IP and LAN_IP to host LAN IP."
