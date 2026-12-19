#!/bin/sh
# 📄 Script: /usr/local/bin/lldp
# 🧪 How to Set It Up
#   chmod +x /usr/local/bin/lldp
#   lldp eth1
 
# Usage: lldp <Interface>
# Example: lldp eth1

if [ -n "$1" ]; then
  INTF="$1"

  # If no extra args, just show neighbors for all interfaces
  if [ "$#" -eq 0 ]; then
    sudo lldpcli show neighbors
  else
    sudo lldpcli show neighbors port "$INTF"
  fi
else
  echo "Usage: lldp [interface]"
  exit 1
fi
