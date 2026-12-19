#!/bin/sh
# 📄 Script: /usr/local/bin/p
# 🧪 How to Set It Up
#   chmod +x /usr/local/bin/p
#   p6 vrf V11 2001:11::1
 
# Usage: p6 vrf <VRF_NAME> <IPv6_ADDRESS>
# Example: p6 vrf V11 2001:11::1

if [ "$1" = "vrf" ] && [ -n "$2" ] && [ -n "$3" ]; then
  VRF_NAME="$2"
  IPV6_ADDR="$3"
  shift 3

  # If no extra args, just ping
  if [ "$#" -eq 0 ]; then
    sudo ip vrf exec "$VRF_NAME" ping6 "$IPV6_ADDR"
  else
    sudo ip vrf exec "$VRF_NAME" ping6 "$@" "$IPV6_ADDR"
  fi
else
  echo "Usage: p6 vrf <VRF_NAME> <IPv6_ADDRESS> [ping options]"
  exit 1
fi
