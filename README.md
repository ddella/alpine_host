# Reference

[networkop/docker-topo](https://github.com/networkop/docker-topo/tree/master/topo-extra-files/host)

## Overview

The Dockerfile allows user to build alpine-host image, using which can be used as clients in the Fabric topology instead of using cEOS switch.

The alpine-hosts contains the following tools:

- libteam
- open-lldp
- sudo
- tcpdump
- scapy
- iperf3

## Host configuration

### Bonding Configuration

Supported bonding modes are:

- lacp
- static
- none (default)

The teaming mode needs to be specified in the containerlab topology.yml file when deploying the fabric.

Example:

```shell
    client1:
      kind: linux
      image: alpine-host
      mgmt_ipv4: 172.100.100.10
      env:
        TMODE: lacp
    client2:
      kind: linux
      image: alpine-host
      mgmt_ipv4: 172.100.100.11
      env:
        TMODE: lacp
```

### L3 configuration

Currently L3 configuration has to be done manually. Following example illustrates setting up:

- VLAN ID
- Interface IP and Netmask
- Route to directly connected GW

```shell
# configure IP and VLAN
/ $ sudo vconfig add team0 110
/ $ sudo ifconfig team0.110 10.1.10.11 netmask 255.255.255.0
/ $ sudo ip link set team0.110 up

# Add route pointing to GW on the leaf switch
/ $ sudo ip route add 10.1.0.0/16 via 10.1.10.1 dev team0.110

# ping GW

/ $ route -n
Kernel IP routing table
Destination     Gateway         Genmask         Flags Metric Ref    Use Iface
0.0.0.0         172.100.100.1   0.0.0.0         UG    0      0        0 eth0
10.1.0.0        10.1.10.1       255.255.0.0     UG    0      0        0 team0.110
10.1.10.0       0.0.0.0         255.255.255.0   U     0      0        0 team0.110
172.100.100.0   0.0.0.0         255.255.255.0   U     0      0        0 eth0

/ $ sudo ping -c 2 10.1.10.1
PING 10.1.10.1 (10.1.10.1): 56 data bytes
64 bytes from 10.1.10.1: seq=0 ttl=64 time=20.531 ms
64 bytes from 10.1.10.1: seq=1 ttl=64 time=5.946 ms

--- 10.1.10.1 ping statistics ---
2 packets transmitted, 2 packets received, 0% packet loss
round-trip min/avg/max = 5.946/13.238/20.531 ms

/ $ arp -a
? (10.1.10.1) at 00:00:00:00:00:01 [ether]  on team0.110
```

## SSH keys

`authorized_keys` holds the **public** keys allowed to log in as `daniel`. It is **not** stored in the repository (see `.gitignore`), never sent in the build context (see `.dockerignore`), and never baked into the images built by the GitLab and GitHub pipelines. Provide your keys in one of these ways.

### 1. Bind mount (recommended)

Mount a file from the Containerlab host into the container. Under `kinds: linux:`, it applies to every Linux node of the topology:

```yaml
topology:
  kinds:
    linux:
      image: ghcr.io/ddella/alpine_host:3.25
      binds:
        - ~/.ssh/authorized_keys:/home/daniel/.ssh/authorized_keys:ro
  nodes:
    client1:
      kind: linux
    client2:
      kind: linux
```

Or for a single node:

```yaml
    client1:
      kind: linux
      image: ghcr.io/ddella/alpine_host:3.25
      binds:
        - ~/.ssh/authorized_keys:/home/daniel/.ssh/authorized_keys:ro
```

- The file is read live: to change the keys, edit the file on the host and redeploy, no rebuild needed.
- Any file works, not only `~/.ssh/authorized_keys`: for example a `lab_keys` file kept next to the topology (and out of git).
- sshd refuses the file unless it is owned by `daniel` (uid 1000) or root, and not writable by group or others. If your user on the Containerlab host is uid 1000 (`id -u`), it already matches; otherwise run `sudo chown 1000 <file>`. In all cases: `chmod 600 <file>`.
- `:ro` keeps the container from changing your host file. With a read-only mount, `SSH_AUTHORIZED_KEYS` (below) is ignored.

### 2. Environment variable

`entrypoint.sh` appends each line of `SSH_AUTHORIZED_KEYS` to `authorized_keys` at start, skipping duplicates:

```yaml
    client1:
      kind: linux
      image: ghcr.io/ddella/alpine_host:3.25
      env:
        SSH_AUTHORIZED_KEYS: |
          ssh-ed25519 AAAA... user@host1
          ssh-ed25519 AAAA... user@host2
```

### 3. Baked into a local image (BuildKit secret)

Put a file named `authorized_keys` next to `build.sh` (or set `AUTHORIZED_KEYS=/path/to/file`), then run `./build.sh alpine:3.25`. Manually:

```shell
K=$HOME/.ssh/authorized_keys
docker build --secret id=authorized_keys,src=$K \
  --build-arg SSH_KEYS_HASH=$(sha256sum < $K | cut -c1-64) -t alpine-host .
```

`SSH_KEYS_HASH` is required: BuildKit does not include secret contents in its cache key. Keep such an image local: anyone who pulls it can read the keys and their comments (user and host names).

### Password and host keys

Password login (`daniel` / `alpine123`) stays enabled for lab use; change it with `--build-arg PASSWORD=...`.

Containers from registry images create new SSH host keys at each start, so SSH warns that the host key changed after a redeploy. For lab addresses, you can skip that check in `~/.ssh/config`:

```
Host 172.100.100.*
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
```

## CI: GitLab and GitHub

Both pipelines do the same thing and run manually only:

| | GitLab | GitHub |
|---|---|---|
| Files | `.gitlab-ci.yml`, `.gitlab/ci/alpine.yml` | `.github/workflows/container_build.yml` |
| Start | Build → Pipelines → New pipeline, or `glab ci run --input "alpine_version:3.25"` | Actions → Run workflow, or `gh workflow run container_build.yml -f alpine_version=3.25` |
| Image | `registry.gitlab.com/<owner>/<project>` | `ghcr.io/<owner>/<repo>` |

They build on native amd64 and arm64 runners, test the image with `ci/test-image.sh` (also usable locally: `ci/test-image.sh alpine-host:latest`), and publish a multi-arch image with these tags:

- `<alpine>-<year>.<month>.<run>`: fixed, e.g. `3.25-2026.12.7`
- `<alpine>`: e.g. `3.25`
- `latest`: unless `tag_latest` is unchecked

Registry images contain no SSH keys: pass `authorized_keys` at runtime (see above). Each container also creates its own SSH host keys at start.
Local builds with `build.sh` bake the host keys into the image (`BAKE_SSH_HOST_KEYS=true`), so they stay the same across redeploys.
