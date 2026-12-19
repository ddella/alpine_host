#!/bin/sh
# Tests an alpine-host image. Used by the GitLab and GitHub pipelines, and locally:
#   ci/test-image.sh alpine-host:latest
# POSIX sh: GitLab runs it in the busybox-based docker image.
set -eu

IMAGE="${1:?usage: $0 <image>}"
NAME="smoke-$$"

echo "== Tools are present and run; no SSH keys of any kind are baked in"
docker run --rm --entrypoint sh "$IMAGE" -euc '
  uname -m; cat /etc/alpine-release
  for b in mcjoin smcroutectl smcrouted pimd pimctl mping msend mreceive dhcptest \
           teamd teamdctl lldpd lldpcli vtysh tcpdump iperf3 scapy create_vrf show; do
    command -v "$b" >/dev/null || { echo "MISSING: $b"; exit 1; }
  done
  dhcptest --help 2>&1 | head -1
  smcrouted -v | head -1
  pimd -v | head -1
  test ! -e "/home/$USER/.ssh/authorized_keys" || { echo "ERROR: authorized_keys in image"; exit 1; }
  ! ls /etc/ssh/ssh_host_*_key 2>/dev/null || { echo "ERROR: SSH host keys in image"; exit 1; }
'

echo "== The entrypoint starts sshd and lldpd, and adds SSH_AUTHORIZED_KEYS"
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$NAME" -e SSH_AUTHORIZED_KEYS="ssh-ed25519 AAAATEST ci@test" "$IMAGE" >/dev/null
sleep 5
docker logs "$NAME"
docker exec "$NAME" sh -c 'pgrep -x sshd >/dev/null && pgrep lldpd >/dev/null && grep -q ci@test "/home/$USER/.ssh/authorized_keys"'

echo "All checks passed"
