# syntax=docker/dockerfile:1
# check=skip=SecretsUsedInArgOrEnv
#
# Alpine host for Containerlab topologies.
#
# To build (see build.sh):
#   docker build -t alpine-host .
#   # Optionally bake your public keys into the image (never stored in the repo):
#   K=$HOME/.ssh/authorized_keys
#   docker build --secret id=authorized_keys,src=$K \
#     --build-arg SSH_KEYS_HASH=$(sha256sum < $K | cut -c1-64) -t alpine-host .
# To run:
#   docker run --rm -d -p 22000:22 --name test --hostname host alpine-host
#   # Or pass the keys at runtime instead:
#   docker run ... -e SSH_AUTHORIZED_KEYS="$(cat ~/.ssh/id_ed25519.pub)" alpine-host
# To access:
#   ssh -p 22000 <docker-host-ip>
# To delete:
#   docker rm -f test
#
# Sources:
#   https://github.com/troglobit/mcjoin/
#   https://github.com/troglobit/smcroute
#   https://github.com/troglobit/pimd
#   https://github.com/troglobit/mping
#   https://github.com/troglobit/mtools
#   https://github.com/CyberShadow/dhcptest

ARG BASE_IMAGE_TAG=alpine:latest
# Git refs (tag or branch) of the tools built from source.
# smcroute >= 3.0.0 uses setsourcefilter(), which musl/Alpine does not provide.
ARG MCJOIN_REF=master
ARG SMCROUTE_REF=2.6.0
ARG PIMD_REF=master
ARG MPING_REF=main
ARG MTOOLS_REF=master
ARG DHCPTEST_REF=master

########################################
###### Build stages ####################
########################################
# Each tool is built in its own stage so BuildKit builds them in parallel
# and a change to one does not rebuild the others.

FROM ${BASE_IMAGE_TAG} AS builder_c
RUN apk add --no-cache git build-base automake autoconf libtool pkgconf linux-headers
WORKDIR /src

FROM builder_c AS mcjoin
ARG MCJOIN_REF
RUN git clone --depth=1 --branch "${MCJOIN_REF}" https://github.com/troglobit/mcjoin.git . && \
    ./autogen.sh && \
    ./configure --prefix=/usr --sysconfdir=/etc --runstatedir=/var/run LDFLAGS="-static" && \
    make -j"$(nproc)" && make install-strip DESTDIR=/out

FROM builder_c AS smcroute
ARG SMCROUTE_REF
RUN git clone --depth=1 --branch "${SMCROUTE_REF}" https://github.com/troglobit/smcroute.git . && \
    ./autogen.sh && \
    ./configure --prefix=/usr --sysconfdir=/etc --runstatedir=/var/run LDFLAGS="-static" && \
    make -j"$(nproc)" && make install-strip DESTDIR=/out

FROM builder_c AS pimd
ARG PIMD_REF
RUN git clone --depth=1 --branch "${PIMD_REF}" https://github.com/troglobit/pimd.git . && \
    ./autogen.sh && \
    ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var && \
    make -j"$(nproc)" && make install-strip DESTDIR=/out && \
    cp pimd.conf pimd.service /out/

FROM builder_c AS mping
ARG MPING_REF
RUN git clone --depth=1 --branch "${MPING_REF}" https://github.com/troglobit/mping.git . && \
    make -j"$(nproc)" && strip mping

FROM builder_c AS mtools
ARG MTOOLS_REF
RUN git clone --depth=1 --branch "${MTOOLS_REF}" https://github.com/troglobit/mtools.git . && \
    make -j"$(nproc)" all && strip msend mreceive

# ldc (not dmd): dmd only exists for x86_64, ldc also for aarch64.
# Linked statically, so the final image needs no D runtime or libunwind.
FROM ${BASE_IMAGE_TAG} AS dhcptest
ARG DHCPTEST_REF
RUN apk add --no-cache git ldc dub build-base llvm-libunwind-static zlib-static
WORKDIR /src
RUN git clone --depth=1 --branch "${DHCPTEST_REF}" https://github.com/CyberShadow/dhcptest.git . && \
    DFLAGS="-static" dub build --build=release --compiler=ldc2 && strip dhcptest

########################################
########### Final stage ################
########################################
FROM ${BASE_IMAGE_TAG}

ARG USER="daniel"
# Lab-only default; override with --build-arg PASSWORD=...
ARG PASSWORD="alpine123"
# false: each container creates its own SSH host keys at start (entrypoint.sh).
# true:  keys are created once at build time, so every container of the image
#        shares them (no known_hosts changes after a redeploy). Use only for
#        local images: anyone who can pull the image gets the private host keys.
ARG BAKE_SSH_HOST_KEYS=false
ENV USER=${USER}

LABEL org.opencontainers.image.title="alpine-host" \
      org.opencontainers.image.description="Alpine Linux host for Containerlab labs: teaming, LLDP, multicast, DHCP and traffic tools"

RUN apk add --no-cache \
      python3 py3-pip py3-requests py3-flask scapy \
      libteam lldpd frr dnsmasq \
      sudo shadow openssh curl jq \
      tcpdump iperf iperf3 iproute2 iputils dhcping unudhcpd

# User, sudo and SSH daemon configuration
RUN adduser -u 1000 -G wheel -D -s /bin/sh "${USER}" && \
    echo "${USER}:${PASSWORD}" | chpasswd && \
    echo "%wheel ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/wheel && \
    chmod 440 /etc/sudoers.d/wheel && \
    install -d -m 700 -o "${USER}" -g wheel "/home/${USER}/.ssh" && \
    if [ "${BAKE_SSH_HOST_KEYS}" = "true" ]; then ssh-keygen -A; fi && \
    sed -i \
      -e 's/^#\?PermitRootLogin .*/PermitRootLogin no/' \
      -e 's/^#\?AllowTcpForwarding .*/AllowTcpForwarding yes/' \
      -e 's/^#\?PasswordAuthentication .*/PasswordAuthentication yes/' \
      -e 's/^#\?Port .*/Port 22/' \
      /etc/ssh/sshd_config && \
    echo "export PS1='\\u@\\h:\\w\\$ '" >> /etc/profile && \
    for f in /etc/profile /root/.profile "/home/${USER}/.profile"; do \
      echo '[ -f /etc/containerlab-env ] && . /etc/containerlab-env' >> "$f"; \
    done && \
    chown "${USER}:wheel" "/home/${USER}/.profile"

# Optional: bake authorized_keys from a BuildKit secret (not part of the build
# context, never in git). BuildKit does not hash secrets into the cache key, so
# SSH_KEYS_HASH (sha256 of the file, set by build.sh) forces a rebuild when the
# keys change, and keeps a key-less build from reusing a cached keyed layer.
ARG SSH_KEYS_HASH=none
RUN --mount=type=secret,id=authorized_keys,required=false \
    if [ -s /run/secrets/authorized_keys ]; then \
      install -m 600 -o "${USER}" -g wheel /run/secrets/authorized_keys "/home/${USER}/.ssh/authorized_keys"; \
      echo "authorized_keys installed"; \
    else \
      echo "No authorized_keys secret given: use SSH_AUTHORIZED_KEYS or a bind mount at runtime"; \
    fi

# Compiled tools
COPY --from=mcjoin   /out/usr/bin/mcjoin                     /usr/bin/
COPY --from=smcroute /out/usr/sbin/smcroutectl /out/usr/sbin/smcrouted /usr/bin/
COPY --from=pimd     /out/usr/sbin/pimd /out/usr/sbin/pimctl /usr/sbin/
COPY --from=pimd     /out/pimd.conf /out/pimd.service        /etc/
COPY --from=mping    /src/mping                              /usr/bin/
COPY --from=mtools   /src/msend /src/mreceive                /usr/bin/
COPY --from=dhcptest /src/dhcptest                           /usr/bin/

# Local scripts
COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh
COPY --chmod=755 create_vrf.sh /usr/local/bin/create_vrf
COPY --chmod=755 lldp.sh       /usr/local/bin/lldp
COPY --chmod=755 team.py       /usr/local/bin/team.py
COPY --chmod=755 p.sh          /usr/local/bin/p
COPY --chmod=755 p6.sh         /usr/local/bin/p6
COPY --chmod=755 show          /usr/local/bin/show
COPY --chmod=755 vrf.script    /usr/share/udhcpc/vrf.script

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
