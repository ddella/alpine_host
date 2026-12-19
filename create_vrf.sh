#!/bin/sh
# Script to create or delete a VRF on an Alpine Linux host
# Usage:
#   create_vrf.sh --create <VLAN_ID> <INTERFACE (team0, eth1, ...)> <IPV4_ADDR> <GW>
#   create_vrf.sh --delete <VLAN_ID> <INTERFACE (team0, eth1, ...)>
# Note: <INTERFACE (team0, eth1, ...)> is the physical interface NOT the VRF or sub-interface

# In the Linux kernel, routing tables 0, 253, 254, and 255 are strictly reserved:
#
# - Table 253: Default routes
# - Table 254: Main routing table
# - Table 255: Local routing table

set -e  # Exit on error

usage() {
  echo "Usage:"
  echo "  $0 --create <VLAN_ID> <INTERFACE (team0, eth1, ...)> <IPV4_ADDR/MASK> <GW>"
  echo "  $0 --delete <VLAN_ID> <INTERFACE (team0, eth1, ...)>"
  echo "  👉 <INTERFACE (team0, eth1, ...)> is the physical interface ★NOT★ the VRF or sub-interface"
  echo "  👉 <IPV4_ADDR/MASK> must be in the form of 10.1.2.3/24"
  exit 1
}

validate_ipv4_cidr() {
  input=$1

  # Must contain a slash
  case $input in
    */*) ;;
    *) return 1 ;;
  esac

  ip=${input%/*}
  mask=${input#*/}

  # Mask must be numeric 0–32
  case $mask in
    ''|*[!0-9]*) return 1 ;;
  esac
  [ "$mask" -ge 0 ] 2>/dev/null && [ "$mask" -le 32 ] || { echo "❗Invalid mask: $mask"; return 1; }

  # Split IP into octets
  oldIFS=$IFS
  IFS=.
  set -- $ip
  IFS=$oldIFS

  [ $# -eq 4 ] || { echo "❗Invalid number of octets"; return 1; }

  for octet; do
    case $octet in
      ''|*[!0-9]*) return 1 ;;
    esac
    [ "$octet" -ge 0 ] 2>/dev/null && [ "$octet" -le 255 ] || { echo "❗Invalid octet: $octet"; return 1; }
  done
  return 0
}

# Check for valid arguments
if [ "$#" -lt 1 ]; then
  usage
fi

MODE="$1"
VLAN="$2"
INTF="$3"
IPV4="$4"
GW="$5"
VRF="VRF_$VLAN"
VLAN_IF="${INTF}.${VLAN}"

# Offset the routing table to avoid reserved Linux tables (253, 254, 255)
TABLE_ID=$((VLAN + 1000))

if [[ ! -d "/sys/class/net/$INTF" ]]; then
  echo "❌ Interface $INTF does not exist"
  exit 1
fi

if [ "$MODE" == "--create" ]; then
  if [[ -z "$VLAN" || -z "$INTF" || -z "$IPV4" || -z "$GW" ]]; then
    echo "--create Missing argument."
    usage
  fi

  if validate_ipv4_cidr "$IPV4"; then
    echo "✅ Valid IPv4: $IPV4"
  else
    echo "❌ Invalid IPv4: $IPV4"
    exit 1
  fi

  echo "🔧 Creating VRF '${VRF}' (Table ${TABLE_ID}) on VLAN ${VLAN} with IP ${IPV4}"
  ERROR=0
  
  # Updated to use TABLE_ID instead of VLAN
  sudo ip link add "${VRF}" type vrf table "${TABLE_ID}" 2>/dev/null || { echo "⚠️ ip link add ${VRF} failed"; ERROR=$((ERROR + 1)); }
  sudo ip link set "${VRF}" up
  # Smart wait: Loop until the interface state is UP
  until [ "$(cat /sys/class/net/${VRF}/operstate 2>/dev/null)" = "up" ] || [ "$(cat /sys/class/net/${VRF}/flags 2>/dev/null)" != "" ]; do true; done

  sudo ip link add link ${INTF} name "${VLAN_IF}" type vlan id "${VLAN}" 2>/dev/null || { echo "⚠️ ip link add link link ${INTF} failed"; ERROR=$((ERROR + 1)); }
  sudo ip link set "${VLAN_IF}" up
  # sudo udevadm settle
  until [ "$(cat /sys/class/net/${VLAN_IF}/operstate 2>/dev/null)" = "up" ] || [ "$(cat /sys/class/net/${VLAN_IF}/flags 2>/dev/null)" != "" ]; do true; done

  sudo ip link set dev "${VLAN_IF}" master "${VRF}"
  sudo ip address add "${IPV4}" dev "${VLAN_IF}" 2>/dev/null || { echo "⚠️ ip address add ${IPV4} failed"; ERROR=$((ERROR + 1)); }
  
  sudo ip route add default via "${GW}" dev "${VLAN_IF}" vrf "${VRF}" 2>/dev/null || { echo "⚠️ ip route add default via ${GW} failed"; ERROR=$((ERROR + 1)); }

  if [ "$ERROR" -eq 0 ]; then
    echo "✅ VRF '${VRF}' setup complete with IP ${IPV4} and default route via ${GW}"
  else
    echo "⚠️ Creation failed with $ERROR warnings."
  fi

elif [ "$MODE" == "--delete" ]; then
  if [[ -z "$VLAN" || -z "$INTF" ]]; then
    echo "--delete Missing argument."
    usage
  fi

  echo "🧹 Deleting VRF '${VRF}' and VLAN interface ${VLAN_IF}"
  ERROR=0
  sudo ip link delete "${VLAN_IF}" || { echo "⚠️ VLAN interface ${VLAN_IF} not found."; ERROR=$((ERROR + 1)); }
  sudo ip link delete "${VRF}" || { echo "⚠️ VRF ${VRF} not found."; ERROR=$((ERROR + 1)); }
  # Smart wait: Loop until the interface state is UP
  until [ "$(cat /sys/class/net/${VRF}/operstate 2>/dev/null)" = "up" ] || [ "$(cat /sys/class/net/${VRF}/flags 2>/dev/null)" != "" ]; do true; done
  
  # Updated to flush the offset TABLE_ID instead of VLAN
  sudo ip route flush table "${TABLE_ID}" || { echo "⚠️ Route table ${TABLE_ID} may already be empty."; ERROR=$((ERROR + 1)); }

  if [ "$ERROR" -eq 0 ]; then
    echo "✅ Cleanup complete. No errors encountered."
  else
    echo "⚠️ Cleanup complete with $ERROR warnings."
  fi

else
  usage
fi
