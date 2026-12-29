#!/bin/sh
# Create the server interface. Usage: wg-server.sh <client public key>. Prints the server public key.
set -e
umask 077
# On Ubuntu hosts AppArmor lets wg open only the files in /etc/wireguard: keep the key there and
# use variables and pipes instead of redirections
mkdir -p /etc/wireguard
key=$(wg genkey)
echo "$key" > /etc/wireguard/server.key
ip link add wg0 type wireguard
wg set wg0 listen-port 51820 private-key /etc/wireguard/server.key peer "$1" allowed-ips 10.8.0.2/32
ip addr add 10.8.0.1/24 dev wg0
ip link set wg0 up
public_key=$(echo "$key" | wg pubkey)
echo "$public_key"
