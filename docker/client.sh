#!/bin/sh
# WireGuard client: publishes its key, then connects when /shared/connect exists
set -e
umask 077
# keep the same key when the container is restarted
[ -s /tmp/key ] || wg genkey > /tmp/key
wg pubkey < /tmp/key > /tmp/pub
chmod 644 /tmp/pub
mv /tmp/pub /shared/client.pub

until [ -s /shared/server.pub ] && [ -e /shared/connect ]; do sleep 0.2; done

ip link add wg0 type wireguard
wg set wg0 private-key /tmp/key peer "$(cat /shared/server.pub)" \
	allowed-ips 10.8.0.1/32 endpoint "$(getent hosts server | awk '{ print $1 }'):51820" persistent-keepalive 5
ip addr add 10.8.0.2/24 dev wg0
ip link set wg0 up
exec sleep infinity
