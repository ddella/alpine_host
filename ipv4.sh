#!/bin/sh
# 📄 Script: /usr/local/bin/ipv4
# 🧪 How to Set It Up
#   chmod +x /usr/local/bin/ipv4 
#   ipv4 vrf V11 10.1.11.102
 
# Usage: ipv4 vrf <VRF_NAME> <command> [args...]
# Example: ipv4 vrf V11 iperf -c

if [ "$1" = "vrf" ] && [ -n "$2" ] && [ -n "$3" ]; then
  VRF_NAME="$2"
  CMD="$3"
  shift 3

  # If no extra args, just command
  if [ "$#" -eq 0 ]; then
    sudo ip vrf exec "$VRF_NAME" "$CMD"
  else
    sudo ip vrf exec "$VRF_NAME" "$CMD" "$@"
  fi
else
  echo "Usage: ipv4 vrf <VRF_NAME> <command> [args...]"
  exit 1
fi
