FROM registry.access.redhat.com/hi/python:3.14-fips@sha256:a367b36b0fc3407fbb59e42792e7562e226e563c4c3af3337e0baa8534f56f43 AS runtime-base

FROM registry.access.redhat.com/hi/python:3.14-fips-builder@sha256:e64419ed95dbb5a881d622dcacf1096910b7f0e6f7ed834533f7fe89fcd166b8 AS builder

USER 0

RUN dnf5 install -y gcc gcc-c++ python3-devel make \
    openssl-devel cyrus-sasl-devel libxcrypt librdkafka-devel && \
    dnf5 clean all

COPY src src
COPY pyproject.toml pyproject.toml

RUN python3 -m pip install --use-pep517 --no-binary confluent-kafka .

# The runtime image is distroless (no shell, no package manager), so install its
# extra RPMs here. /overlay starts with only the runtime image's rpmdb, so dnf
# treats the base packages as already installed. It writes just the new
# packages' files plus the updated rpmdb, which are copied onto the runtime
# image as-is. That keeps the libraries visible to image scanners.
#
# To add a runtime RPM: add it to this dnf5 install line and to
# hermetic/rpms.in.yaml, then regenerate hermetic/rpms.lock.yaml.
#
# - tsflags=noscripts: the runtime image has no shell to run RPM scriptlets.
# - rpmdb --rebuilddb: fold the rpmdb into a single rpmdb.sqlite, like the base.
# - rm -rf: drop dnf's own logs, cache and state so they don't overwrite the
#   base image's copies.
COPY --from=runtime-base /usr/lib/sysimage/rpm /overlay/usr/lib/sysimage/rpm
RUN dnf5 install -y --installroot=/overlay --use-host-config --nodocs \
        --setopt=tsflags=noscripts \
        librdkafka lz4-libs cyrus-sasl-lib libxcrypt && \
    dnf5 clean all --installroot=/overlay --use-host-config && \
    rpmdb --root /overlay --rebuilddb && \
    rm -rf /overlay/var /overlay/run /overlay/usr/lib/sysimage/libdnf5 \
        /overlay/usr/lib/sysimage/rpm/rpmdb.sqlite-*

FROM runtime-base

COPY --from=builder /overlay/ /
COPY --from=builder /usr/local/lib/ /usr/local/lib/
COPY --from=builder /usr/local/lib64/ /usr/local/lib64/
COPY --from=builder /usr/local/bin/ /usr/local/bin/

COPY default_map.yaml /opt/app-root/src/default_map.yaml
COPY rhosak_map.yaml /opt/app-root/src/rhosak_map.yaml
COPY licenses/LICENSE /licenses/LICENSE

USER 1001

CMD ["storage_broker_consumer_api"]
