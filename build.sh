#!/bin/bash

### RUN the container
# docker run -d --name host99 --hostname host99 --network ceos_clab --ip 172.31.255.99  -p 22099:22 alpine-host:latest
# ssh -p 22099 10.61.0.91
# docker rm -f host99

# Change the version
# VERSION="alpine:3.23.0"
# VERSION="alpine:3.23.3"
# VERSION="alpine:3.23.4"
VERSION="alpine:3.24.1"

# Check if an argument was provided
if [ -z "$1" ]; then
  echo "Usage: $0 <base_image_tag>"
  echo "  Example: $0 ${VERSION}"
  exit 1
fi

BASE_IMAGE="$1"
IMAGE_NAME_TAG="alpine-host:${BASE_IMAGE}"

# Part 1: Image Name (removes everything from the colon to the end)
# IMAGE_NAME_TAG="${BASE_IMAGE%%:*}"
IMAGE_NAME_TAG="alpine-host"
# Part 2: Tag (removes everything up to and including the colon)
IMAGE_TAG="${BASE_IMAGE#*:}"

echo "Building image: [${IMAGE_NAME_TAG}] using base tag: [${IMAGE_TAG}]"

# SSH public keys are passed as a BuildKit secret: never in git, never in the build context.
# Override the file with: AUTHORIZED_KEYS=/path/to/keys ./build.sh ...
AUTHORIZED_KEYS="${AUTHORIZED_KEYS:-$(dirname "$0")/authorized_keys}"
SECRET_ARGS=()
if [[ -s "${AUTHORIZED_KEYS}" ]]; then
  echo "Using authorized_keys from: ${AUTHORIZED_KEYS}"
  SECRET_ARGS=(--secret "id=authorized_keys,src=${AUTHORIZED_KEYS}"
               --build-arg "SSH_KEYS_HASH=$(sha256sum < "${AUTHORIZED_KEYS}" | cut -c1-64)")
else
  echo "⚠️  No authorized_keys found: pass SSH_AUTHORIZED_KEYS at runtime or bind-mount it"
fi

# Use --build-arg to pass the variable from the script to the Dockerfile
# docker build --network=host \
DOCKER_BUILDKIT=1 docker build \
  "${SECRET_ARGS[@]}" \
  --build-arg BASE_IMAGE_TAG="${BASE_IMAGE}" \
  --build-arg BAKE_SSH_HOST_KEYS=true \
  -t "${IMAGE_NAME_TAG}:${IMAGE_TAG}" -t ${IMAGE_NAME_TAG}:latest .

rc=$?
if [[ $rc -eq 0 ]]; then
  printf "✅ Build succeeded (Exit status: %s)\n" "$rc"
  printf "Check to see if you can delete the old version(s) with the command: 'docker image ls'\n"
else
  echo "❌ Build failed (Exit status: $rc)"
fi
