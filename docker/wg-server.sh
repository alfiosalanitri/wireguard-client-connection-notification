#!/bin/sh
# Create the server interface. Usage: wg-server.sh <client public key>. Prints the server public key.
set -e
umask 077
wg genkey > /tmp/key
ip link add wg0 type wireguard
wg set wg0 listen-port 51820 private-key /tmp/key peer "$1" allowed-ips 10.8.0.2/32
ip addr add 10.8.0.1/24 dev wg0
ip link set wg0 up
wg pubkey < /tmp/key
