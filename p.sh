#!/bin/sh
# 📄 Script: /usr/local/bin/p
# 🧪 How to Set It Up
#   chmod +x /usr/local/bin/p
#   p vrf V11 10.1.11.102
 
# Usage: p vrf <VRF_NAME> <IPv4_ADDRESS>
# Example: p vrf V11 10.1.11.102

if [ "$1" = "vrf" ] && [ -n "$2" ] && [ -n "$3" ]; then
  VRF_NAME="$2"
  IP_ADDR="$3"
  shift 3

  # If no extra args, just ping
  if [ "$#" -eq 0 ]; then
    sudo ip vrf exec "$VRF_NAME" ping "$IP_ADDR"
  else
    sudo ip vrf exec "$VRF_NAME" ping "$@" "$IP_ADDR"
  fi
else
  echo "Usage: p vrf <VRF_NAME> <IPv4_ADDRESS> [ping options]"
  exit 1
fi
