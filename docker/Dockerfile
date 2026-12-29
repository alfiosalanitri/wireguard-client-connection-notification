# Images of the test lab, see docker/lab.sh
ARG BASE_IMAGE=debian:stable-slim

# WireGuard client. Its filesystem is also the "wireguard" container of the engine images.
FROM alpine:3 AS client
RUN apk add --no-cache wireguard-tools-wg
COPY client.sh wg-server.sh /lab/
CMD ["sh", "/lab/client.sh"]

# Fake Telegram, Gotify and WGDashboard
FROM python:3-alpine AS mock
RUN apk add --no-cache openssl
COPY mock.py /lab/
CMD ["python", "-u", "/lab/mock.py"]

# Server with WireGuard on the host
FROM ${BASE_IMAGE} AS server
RUN if command -v apt-get; then \
		apt-get update && \
		apt-get install -y --no-install-recommends ca-certificates cron curl iproute2 jq wireguard-tools && \
		rm -rf /var/lib/apt/lists/*; \
	else \
		dnf install -y --setopt=install_weak_deps=False cronie iproute jq wireguard-tools && dnf clean all; \
	fi
COPY server.sh wg-server.sh /lab/
CMD ["bash", "/lab/server.sh"]

# Server with WireGuard inside a docker or podman container: wg is not installed here
FROM debian:stable-slim AS engine
ARG ENGINE_PACKAGES
RUN apt-get update && \
	apt-get install -y --no-install-recommends ca-certificates cron curl jq ${ENGINE_PACKAGES} && \
	rm -rf /var/lib/apt/lists/*
COPY --from=client / /opt/wireguard-root
COPY server.sh wg-server.sh /lab/
CMD ["bash", "/lab/server.sh"]

# Tools for "make check"
FROM debian:stable-slim AS tools
RUN apt-get update && \
	apt-get install -y --no-install-recommends bats ca-certificates curl jq make shellcheck && \
	rm -rf /var/lib/apt/lists/*
