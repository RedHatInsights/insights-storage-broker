FROM registry.access.redhat.com/hi/python:3.14-fips-builder@sha256:33be274861dfdeafe6f7b643ca4c231dfa459e8af04cf1ff0de3de7fcbe2cd27 AS builder

USER 0

RUN dnf5 install -y gcc gcc-c++ python3-devel make \
    openssl-devel cyrus-sasl-devel libxcrypt librdkafka-devel && \
    dnf5 clean all

COPY src src
COPY pyproject.toml pyproject.toml

RUN python3 -m pip install --use-pep517 --no-binary confluent-kafka .

# Stage only the runtime shared libraries owned by these RPMs so the distroless
# runtime image gets exactly what librdkafka needs.
RUN mkdir -p /runtime-libs && \
    rpm -ql librdkafka lz4-libs cyrus-sasl-lib libxcrypt | \
    grep '^/usr/lib64/' | \
    xargs cp -a --parents -t /runtime-libs

FROM registry.access.redhat.com/hi/python:3.14-fips@sha256:40c027552648a3c5c3048d28b706ac235ad691bc54ac97d85c70457500efbb0b

COPY --from=builder /runtime-libs/ /
COPY --from=builder /etc/ld.so.cache /etc/ld.so.cache
COPY --from=builder /usr/local/lib/ /usr/local/lib/
COPY --from=builder /usr/local/lib64/ /usr/local/lib64/
COPY --from=builder /usr/local/bin/ /usr/local/bin/

COPY default_map.yaml /opt/app-root/src/default_map.yaml
COPY rhosak_map.yaml /opt/app-root/src/rhosak_map.yaml
COPY licenses/LICENSE /licenses/LICENSE

USER 1001

CMD ["storage_broker_consumer_api"]
