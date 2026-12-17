#!/bin/sh
# Runs nomad/ci/test.sh inside a fresh privileged debian:12-slim container
# (CI starts it through Docker-in-Docker). Installs the pinned Nomad release and
# frees the cgroup v2 controllers so the throwaway Nomad client can start.
#
# Needs NOMAD_VERSION and NOMAD_SHA256.
set -eu
: "${NOMAD_VERSION:?}" "${NOMAD_SHA256:?}"

apt-get update -qq
apt-get install -y -qq --no-install-recommends ca-certificates openssl unzip wget >/dev/null

zip="nomad_${NOMAD_VERSION}_linux_amd64.zip"
wget -q "https://releases.hashicorp.com/nomad/${NOMAD_VERSION}/${zip}"
echo "${NOMAD_SHA256}  ${zip}" | sha256sum -c -
unzip -q "$zip" nomad -d /usr/local/bin
rm "$zip"
nomad version

# cgroup v2 in a container: move this container's processes out of the root
# cgroup so the Nomad client can enable controllers (same as docker:dind does).
if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
    mkdir -p /sys/fs/cgroup/init
    xargs -rn1 < /sys/fs/cgroup/cgroup.procs > /sys/fs/cgroup/init/cgroup.procs 2>/dev/null || true
    sed -e 's/ / +/g' -e 's/^/+/' < /sys/fs/cgroup/cgroup.controllers > /sys/fs/cgroup/cgroup.subtree_control || true
fi

exec ./nomad/ci/test.sh
