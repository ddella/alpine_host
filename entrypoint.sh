#!/bin/sh

# Dump runtime environment variables (excluding noisy ones)
env | grep -vE '^PWD=|^HOME=|^PATH=|^SHLVL=|^_|^SSH_AUTHORIZED_KEYS=' > /etc/containerlab-env

# Re-run script as root if needed
if [ "$(id -u)" != "0" ]; then
  exec sudo --preserve-env=TMODE,TINTF,TACTIVE,TBACKUP,SSH_AUTHORIZED_KEYS "$0" "$@"
fi

# Default teaming mode is NONE if variable not defined.
# 'NONE' means no teaming is applied.
TMODE="${TMODE:-NONE}"
echo "Teaming mode is: $TMODE"

# Test if TMODE is NOT "NONE"
if [[ "$TMODE" != "NONE" ]]; then
  # build an array: interfaces from TINTF (comma, space or dash separated)
  TINTF="${TINTF:-eth1,eth2}"
  # Replaces any - or space characters with commas.
  TINTF="${TINTF//[- ]/,}"
  echo "Teaming interfaces from TINTF: $TINTF"
  IFS=',' set -- $TINTF
  for intf; do
    echo "Interface: $intf"
  done | sed '$!s/$//'

  # Wait for interfaces to be up
  IFS=',' set -- $TINTF
  for intf; do
    while [ "$(cat /sys/class/net/${intf}/operstate 2>/dev/null)" != "up" ]; do
      echo "Waiting for ${intf} to come up..."
      sleep 2
    done
    echo -n "${intf} operstate: "; cat /sys/class/net/${intf}/operstate
  done | sed '$!s/$//'

  # Generate teamd config based on TMODE
  CONFIG_DIR="/home/${USER:-daniel}"
  case "$TMODE" in
    lacp)
      TARG="$CONFIG_DIR/teamd-lacp.conf"
      # TINTF="${TINTF:-eth1,eth2}"
      {
        echo '{'
        echo '  "device": "team0",'
        echo '  "runner": {'
        echo '    "name": "lacp",'
        echo '    "active": true,'
        echo '    "fast_rate": true,'
        echo '    "tx_hash": ["eth", "ipv4", "ipv6"]'
        echo '  },'
        echo '  "link_watch": {"name": "ethtool"},'
        echo '  "ports": {'

        IFS=',' set -- $TINTF
        for intf; do
          echo "    \"$intf\": {}"
        done | sed '$!s/$/,/'

        echo '  }'
        echo '}'
      } > "$TARG"
      ;;
    static)
      TARG="$CONFIG_DIR/teamd-static.conf"
      {
        echo '{'
        echo '  "device": "team0",'
        echo '  "runner": {"name": "roundrobin"},'
        echo '  "ports": {'

        IFS=',' set -- $TINTF
        for intf; do
          echo "    \"$intf\": {}"
        done | sed '$!s/$/,/'

        echo '  }'
        echo '}'
      } > "$TARG"
      ;;
    active-backup)
      TARG="$CONFIG_DIR/teamd-active-backup.conf"
      {
        echo '{'
        echo '  "device": "team0",'
        echo '  "runner": {"name": "activebackup"},'
        echo '  "link_watch": {"name": "ethtool"},'
        echo '  "ports": {'

        IFS=',' set -- $TINTF
        prio=100
        for intf; do
          echo "    \"$intf\": {\"prio\": $prio}"
          prio=-10
        done | sed '$!s/$/,/'

        echo '  }'
        echo '}'
      } > "$TARG"
      ;;
  esac

  echo "Team config file: $TARG"
  # Apply teaming if applicable
  if [ -n "$TARG" ]; then
    teamd -v
    teamd -k -f "$TARG"

    # Bring down all interfaces in TINTF
    IFS=',' set -- $TINTF
    for intf; do
      ip link set "$intf" down
    done

    # Start teamd with the config
    teamd -d -r -f "$TARG"

    # Bring up the team interface
    ip link set team0 up
    UPLINK="team"
  fi
  echo "Uplink interface: ${UPLINK:-eth1}"

  # Prints the LLDP neighbors from all interfaces
  IFS=',' set -- $TINTF
  for intf; do
    echo -n "neighbor on ${intf}: "; lldpcli show neighbor ports ${intf}
  done | sed '$!s/$//'

  # Print LACP status if applicable
  if [ "$TMODE" = "lacp" ]; then
    echo "LACP status:"
    teamdctl team0 state
  fi
fi

# Start LLDP daemon
echo "Starting LLDP daemon..."
lldpd

# Generate SSH host keys if they do not exist
echo "Checking SSH host keys..."
ssh-keygen -A

# SSH client key and authorized_keys for the lab user
SSH_USER="${USER:-daniel}"
SSH_DIR="/home/${SSH_USER}/.ssh"
install -d -m 700 -o "$SSH_USER" -g wheel "$SSH_DIR"
if [ ! -f "$SSH_DIR/id_ed25519" ]; then
  su "$SSH_USER" -c "ssh-keygen -q -t ed25519 -N '' -f '$SSH_DIR/id_ed25519'"
fi
# Keys passed at runtime (e.g. containerlab 'env: SSH_AUTHORIZED_KEYS: ...')
if [ -n "$SSH_AUTHORIZED_KEYS" ] && [ -w "$SSH_DIR" ]; then
  AK="$SSH_DIR/authorized_keys"
  # touch, not [ -w ]: as root, busybox [ -w ] is true even on a read-only bind mount.
  if touch "$AK" 2>/dev/null; then
    printf '%s\n' "$SSH_AUTHORIZED_KEYS" | while IFS= read -r key; do
      [ -n "$key" ] && ! grep -qxF "$key" "$AK" && echo "$key" >> "$AK"
    done
    chown "$SSH_USER:wheel" "$AK" && chmod 600 "$AK"
    echo "authorized_keys updated from SSH_AUTHORIZED_KEYS"
  else
    echo "authorized_keys is read-only (bind mount): SSH_AUTHORIZED_KEYS ignored"
  fi
fi

# Start SSH daemon in foreground
echo "Starting SSH daemon..."
exec /usr/sbin/sshd -D
